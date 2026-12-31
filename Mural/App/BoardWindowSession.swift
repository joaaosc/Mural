import MuralKit
import Observation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import os

#if DEBUG
import MuralSync
#endif

struct BoardImportDestination: Equatable, Sendable {
    let route: BoardRoute
    let boardID: BoardID
    /// Stable identity of the session/panel presentation.  Autosave and
    /// revision generations are persistence details, not panel identity.
    let presentationEpoch: UUID
    let folderID: UUID?
    let anchor: BoardPoint?

    init(
        route: BoardRoute,
        boardID: BoardID,
        presentationEpoch: UUID,
        folderID: UUID?,
        anchor: BoardPoint? = nil
    ) {
        self.route = route
        self.boardID = boardID
        self.presentationEpoch = presentationEpoch
        self.folderID = folderID
        self.anchor = anchor
    }
}

/// Aviso de conclusão mostrado num alerta, com o título próprio de cada caso.
struct SessionNotice: Identifiable, Equatable, Sendable {
    let title: String
    let message: String
    var id: String { title + "\n" + message }
}

struct MuralExportTransfer: Equatable, Sendable {
    let operationID: UUID
    let route: BoardRoute
    let boardID: BoardID
    let generation: UInt64
    let packageURL: URL
}

struct DetailScrollMetrics: Equatable {
    var containerSize: CGSize = .zero
    var contentSize: CGSize = .zero
    var contentInsets: EdgeInsets = EdgeInsets()
    var visibleRect: CGRect = .zero

    init() {}

    init(_ geometry: ScrollGeometry) {
        containerSize = geometry.containerSize
        contentSize = geometry.contentSize
        contentInsets = geometry.contentInsets
        visibleRect = geometry.visibleRect
    }
}

/// Identidade da apresentação que está autorizada a restaurar/capturar uma
/// posição.  A navegação pode trocar de item sem recriar imediatamente a
/// árvore SwiftUI; por isso o item sozinho não identifica um callback válido.
struct ReadingPresentationToken: Hashable, Sendable {
    let boardID: BoardID
    let generation: UInt64
    let navigationGeneration: UInt64
    let itemID: UUID
}

typealias ReadingPresentationFinalizer = @MainActor () -> Void

#if DEBUG
/// Por que o que chegou do iCloud não foi aplicado nesta janela. Quem pediu (o coordenador) mantém o estado antigo e busca a zona
/// inteira de novo, então nenhum dos dois casos perde o que está no iCloud.
enum BoardSyncApplyError: PortugueseLocalizedError, Equatable {
    /// A janela ainda não carregou o mural ou já fechou: quem chama usa outra sessão do mesmo mural.
    case unavailable
    /// A junção não pôde ser gravada no disco; o motivo específico do erro é opcional.
    case saveFailed(String?)
    /// Faltou espaço em disco neste Mac ao copiar arquivos vindos do iCloud.
    case diskFull
    /// O modelo recusou trocar o mural em memória (ex.: mural bloqueado para edição).
    case boardCouldNotBeReplaced
    /// A sessão permaneceu com alterações pendentes após a gravação.
    case pendingChangesRemain

    var errorDescription: String? {
        switch self {
        case .unavailable:
            String(
                localized: "O mural não está aberto nesta janela para receber o que chegou do iCloud.",
                comment: "Erro de sincronização com o iCloud")
        case .saveFailed(let reason?):
            String(
                localized: "O que chegou do iCloud não pôde ser gravado neste Mac: \(reason)",
                comment: "Erro de sincronização com o iCloud: o valor é o motivo específico, uma frase completa")
        case .saveFailed(nil):
            String(
                localized: "O que chegou do iCloud não pôde ser gravado neste Mac.",
                comment: "Erro genérico de sincronização com o iCloud ao gravar no disco")
        case .diskFull:
            String(
                localized: "O que chegou do iCloud não pôde ser gravado neste Mac por falta de espaço em disco.",
                comment: "Erro de sincronização com o iCloud quando não há espaço livre no Mac")
        case .boardCouldNotBeReplaced:
            String(
                localized: "O que chegou do iCloud não pôde ser gravado neste Mac porque o mural não pôde ser atualizado.",
                comment: "Erro de sincronização com o iCloud quando o mural em memória não aceitou a atualização")
        case .pendingChangesRemain:
            String(
                localized: "O que chegou do iCloud não pôde ser gravado neste Mac porque o mural continua com mudanças sem gravar.",
                comment: "Erro de sincronização com o iCloud quando alterações ficaram pendentes após gravar")
        }
    }
}
#endif

/// Adaptador MainActor de uma sessão de domínio para uma janela SwiftUI.
/// Cada instância pertence a exatamente um `BoardID`; não há estado de mural atual.
@MainActor
@Observable
final class BoardWindowSession {
    let boardID: BoardID
    let route: BoardRoute
    let registry: BoardSessionRegistry
    let zoom: CanvasZoomController
    let actions: FocusedBoardActions
    /// Os momentos curtos dos cartões deste mural (chegar, receber um cartão, encaixar), lidos pelo filtro de cada cartão.
    let moments = CardMoments()
    /// O foco de luz de quando a busca leva a um cartão (`RevealSpotlight`), desenhado por uma camada só sobre o mural.
    let spotlight = RevealSpotlight()
    /// O brilho que percorre a ligação recém-criada (`ConnectorGlint`), desenhado por uma camada só no mural.
    let connectorGlint = ConnectorGlint()
    /// Changes only when this presentation is explicitly invalidated.  It is
    /// deliberately independent of the board's autosave generation.
    private(set) var presentationEpoch = UUID()

    private(set) var model: BoardModel?
    private(set) var domainSession: BoardSession?
    private(set) var workspace: BoardWorkspaceState = .default
    /// Geração do domínio: avança a cada autosave. Só serve para saber se o conteúdo
    /// mudou (ex.: entre preparar e entregar uma exportação), nunca para validar callbacks.
    private(set) var generation: UInt64 = 0
    /// Identidade da apresentação carregada: muda só quando a sessão é (re)carregada.
    /// Tokens de restauração e leitura usam esta geração; se usassem a do autosave, um
    /// salvamento no meio da restauração deixaria a tela sem clique para sempre.
    private(set) var presentationGeneration: UInt64 = 0
    /// Depois de fechada (janela fechada, rascunho promovido), a janela não grava mais.
    private(set) var isClosed = false
    /// O armazém das fotos dos contatos desta sessão; criado no primeiro contato (`contactThumbnailStore()`).
    @ObservationIgnored var contactThumbnails: ContactThumbnailStore?
    private(set) var restorationPhase: CanvasRestorationPhase = .loading
    private(set) var error: String?
    /// A conferência das referências a arquivo em andamento: uma por vez (ver `requestFileReferenceRefresh`).
    @ObservationIgnored var fileReferenceRefreshTask: Task<Void, Never>?
    private(set) var isDirty = false
    private(set) var isSaving = false
    /// O rascunho está virando mural salvo (`promoteDraft`): um segundo pedido é ignorado e o ⌘S fica desligado.
    private(set) var isPromoting = false
    /// A promoção já gravou e copia o rascunho para o mural salvo: o modelo fica só para ver até ela acabar.
    private var isCopyingDraft = false
    private(set) var navigationGeneration: UInt64 = 0
    private(set) var readingPositions: [UUID: ReadingPosition] = [:]
    /// Tema próprio do mural (nome da paleta), copiado do estado de visualização como `readingPositions`: quem lê só isto
    /// não é reexecutado a cada gravação do enquadramento ou da rolagem.
    private(set) var themePalette: String?
    /// A escolha de dobrar os parágrafos de cada nota, copiada do estado de visualização como `themePalette`: os cartões leem
    /// só isto, e não o `workspace`, que muda a cada rolagem e zoom. Quem não está aqui segue o ajuste global.
    private(set) var foldOverrides: [UUID: Bool] = [:]
    private(set) var captionDrafts: [UUID: String] = [:]
    /// A célula sob o cursor numa tabela criada no mural (`BoardWindowSession+Tables`). Nenhuma view a lê.
    @ObservationIgnored var cellDraft: (itemID: UUID, draft: TableCellDraft)?
    /// A função como está na página aberta (`BoardWindowSession+Plots`), até soltar o controle ou sair do campo.
    @ObservationIgnored var plotDraft: (itemID: UUID, plot: PlotSnapshot)?
    private(set) var importDestination: BoardImportDestination?
    /// Os tipos que o painel de arquivos aceita neste pedido: qualquer arquivo em "Arquivos…", só áudio no Gravador.
    private(set) var importContentTypes: [UTType] = PasteboardImporter.importableTypes
    /// O painel deste pedido escolhe vCards de contato: `importFiles` os lê como cartões de contato (`importContactFiles`) em vez
    /// de importá-los como arquivos.
    private(set) var importsContacts = false
    /// Arquivos com várias planilhas à espera da escolha, um por vez (`WorkbookChoiceSheet`).
    var workbookChoices: [WorkbookChoice] = []
    /// O cartão de tabela com o editor de gráfico aberto.
    var chartEditing: ChartEditRequest?
    /// O cartão com a folha de exportar figura aberta, como estava ao pedir.
    var figureExport: BoardItem?
    private(set) var exportTransfer: MuralExportTransfer?
    private(set) var exportDocument: MuralPackageDocument?
    private(set) var isPreparingExport = false
    /// Frase de progresso da exportação ou do envio de imagem e de cópia ("Preparando imagem…"); `nil` sem nada em andamento.
    /// Mostrada numa faixa discreta no topo da janela; também bloqueia uma segunda exportação ou envio.
    var exportProgress: String?
    var isMarkdownExportPresented = false
    @ObservationIgnored weak var exportConsent: RemoteContentConsent?
    /// Andamento da importação de Fotos ou de Arquivos em curso ("Importando 3 de 10 fotos…"); `nil` sem nenhuma. A faixa do topo
    /// o mostra com Cancelar (`cancelImport`).
    private(set) var importProgress: String?
    /// A pessoa pediu para cancelar e a tarefa ainda espera o item em curso voltar: a faixa apaga o Cancelar.
    private(set) var isCancellingImport = false
    /// Outra aba ou a galeria está na frente: os avisos falados da importação ficam calados (falariam de um mural fora de vista).
    private(set) var isPresentationSuspended = false
    /// Por onde saem os avisos falados da importação; os testes trocam para contar quais saíram.
    @ObservationIgnored var postAnnouncement: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    /// Aviso leve depois de uma exportação (mural grande, miniaturas em cinza); some sozinho.
    var exportWarning: String?
    private(set) var isFinishingExport = false
    var isExporterPresented = false
    /// A folha que pergunta sobre a localização antes do painel de salvar a cópia.
    var isSaveCopyOptionsPresented = false
    /// O painel de salvar das exportações em arquivo desta janela (imagem do mural, nota).
    let fileExport = FileExportController()
    var notice: SessionNotice?
    /// Cartões marcados com ⌘-clique para apagar de uma vez. Valem só no nível aberto
    /// (mural ou pasta); trocar de nível limpa a marcação.
    private(set) var selectedItemIDs: Set<UUID> = []
    /// A ligação marcada com um clique no mural (desenhada mais grossa, na cor de destaque): ⌫ a apaga antes dos cartões marcados
    /// e Esc tira a marcação. Trocar de nível a limpa, e a ligação que sai do mural (apagada, levada com o cartão, desfeita ou
    /// tirada pelo iCloud) deixa de valer na gravação seguinte (`captureBoardIfNeeded`).
    private(set) var selectedConnectorID: UUID?
    /// Modo de marcar ligado pelo menu Cartão: o seletor fica aberto, e o clique marca, sem precisar segurar ⌘. Esc e Cancelar desligam.
    private(set) var isMarkingMode = false
    /// As ferramentas de desenho desta janela (menu Desenhar). Abrir uma pasta ou uma página desliga a ferramenta: só se desenha
    /// no mural (`canDraw`).
    let ink: InkToolbox
    /// ⌘ segurado por um instante: os cartões mostram o seletor mesmo sem nada marcado.
    var isCommandSelecting = false
    /// Nota ou post-it aberto no modo de edição.
    private(set) var editingItemID: UUID?
    private(set) var noteDrafts: [UUID: NoteDraft] = [:]
    /// A gravação do rascunho que espera a pausa na digitação (`setNoteDraft`).
    @ObservationIgnored private var noteDraftSave: Task<Void, Never>?
    /// Tarefas de colagem de imagens em notas ainda em andamento, canceladas ao fechar a janela.
    @ObservationIgnored private var pendingNoteImageTasks: [UUID: Task<Void, Never>] = [:]
    /// O cartão como estava quando o rascunho começou: a pausa na digitação já grava o rascunho no mural, então só ele diz se a
    /// pessoa digitou algo nesta edição (`reconcileDrafts`, cartão apagado em outro Mac). Trocado a cada rascunho novo.
    @ObservationIgnored private var noteDraftOrigins: [UUID: NoteDraft] = [:]
    /// Pausa na digitação depois da qual o rascunho vai ao mural, sem sair da edição.
    private static let noteDraftSavePause = Duration.milliseconds(2500)
    /// Rascunhos que não puderam ser gravados e continuam disponíveis para cópia.
    private(set) var draftNeedingCopyItemIDs: Set<UUID> = []

    var draftNeedingCopyItemID: UUID? {
        draftNeedingCopyItemIDs.sorted { $0.uuidString < $1.uuidString }.first
    }

    var path: [Destination] = []
    /// O cartão de nota ou post-it que acabou de ser criado pela página de edição: quando ela fecha e o mural volta à frente, o
    /// mural vai até ele se nasceu fora da área visível.
    @ObservationIgnored var pendingRevealItemID: UUID?
    var filter: BoardFilter?
    /// Destaque por cor; não é gravado e some ao trocar de nível, como cada nível começa sem filtro.
    var colorFilter: TagColor?
    var isImporterPresented = false

    @ObservationIgnored private var restoration = CanvasRestorationStateMachine()
    @ObservationIgnored private var pendingBoard: Board?
    @ObservationIgnored private var pendingWorkspace: BoardWorkspaceState?
    @ObservationIgnored private var pendingBoardSequence: UInt64?
    @ObservationIgnored private var pendingWorkspaceSequence: UInt64?
    /// A sequência do mural mais novo já entregue ao domínio. Uma gravação capturada antes dele e que só roda depois (uma junção do
    /// iCloud entrou na fila à frente dela) não o desfaz: o mural da junção parte do `model.board` vivo, que já a inclui.
    @ObservationIgnored private var deliveredBoardSequence: UInt64 = 0
    @ObservationIgnored private var deliveredWorkspaceSequence: UInt64 = 0
    @ObservationIgnored private var pendingWriteCount = 0
    @ObservationIgnored private var mutationSequence: UInt64 = 0
    @ObservationIgnored private var pendingAutosaveDebounce: Task<Void, Never>?
    @ObservationIgnored private var sessionPipeline: Task<Void, Never>?
    @ObservationIgnored private var leaveFlushTask: Task<Void, Never>?
    /// A `mutationSequence` que a última gravação de saída entregou à fila e viu gravada.
    @ObservationIgnored private var leaveFlushedSequence: UInt64?
    @ObservationIgnored private var windowCloseTask: Task<Void, Never>?
    @ObservationIgnored private var windowCloseHandled = false
    /// O fechamento começou e ainda não terminou: a última edição pode não ter chegado à sessão de domínio.
    var isClosing: Bool { windowCloseHandled && !isClosed }
    /// Prazo para esperar o fechamento de outra janela do mesmo mural antes de carregar; passou dele, erro em vez do mural velho.
    private static let closingWaitDeadline = Duration.seconds(15)
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    /// A importação em curso, de Fotos ou de Arquivos (`startImport`). Uma por vez: a segunda é recusada.
    @ObservationIgnored private var photoImportTask: Task<Void, Never>?
    @ObservationIgnored private var photoImportOperationID: UUID?
    @ObservationIgnored private let cleanupTransferOperation: @Sendable (URL) async throws -> Void
    @ObservationIgnored private var pendingSaveCopyResult: Result<URL, any Error>?
    @ObservationIgnored private(set) var restoreTarget: CGPoint?
    /// A última gravação falhou e ainda não foi repetida com sucesso. Observável: o aviso mostra "Tentar gravar novamente".
    private(set) var autosaveFailed = false
    /// O mural como foi gravado pelo último `flush()` bem-sucedido (ou como estava no disco ao carregar). É o que vai ao iCloud
    /// (regra 1): nunca o `model.board`, que pode ter edições ainda não gravadas, para nada subir que um travamento do app
    /// pudesse desfazer aqui. `nil` antes de carregar e quando a sessão abriu com mudanças que ainda não estavam no disco (uma sessão
    /// suja de outra janela): quem precisa do mural lê o disco até a primeira gravação.
    @ObservationIgnored private(set) var lastPersistedBoard: Board?
    /// Chamado depois de cada gravação bem-sucedida, com o mural gravado. `fromRemote` é `true` quando foi a gravação de um
    /// `applyRemote` sem edição local junto (regra 3): quem escuta não pede pendências, porque o coordenador as calcula com o estado
    /// novo já gravado. Com edição local na mesma gravação, `fromRemote` é `false`: há o que enviar.
    @ObservationIgnored var onPersisted: (@MainActor (_ board: Board, _ fromRemote: Bool) -> Void)?
    /// Chamado quando uma gravação mudou a data de atualização do mural, para a barra lateral e a galeria relerem a lista (ordem
    /// por "Recentes", datas). No máximo uma vez por gravação, e só quando a data de fato mudou: o autosave já agrupa as teclas.
    @ObservationIgnored var onManifestUpdated: (@MainActor () -> Void)?
    /// Chamado quando a navegação interna (raiz, pasta ou página de cartão) muda por ação da pessoa.
    @ObservationIgnored var onNavigationChanged: (@MainActor ([Destination]) -> Void)?
    /// Caminho pedido por Voltar/Avançar para uma aba reaberta que ainda está carregando do disco.
    @ObservationIgnored private var pendingHistoryPath: [Destination]?
    @ObservationIgnored private var restoringReadingItems: [UUID: ReadingPresentationToken] = [:]
    @ObservationIgnored private var readingFinalizers: [ReadingPresentationToken: ReadingPresentationFinalizer] = [:]
    /// Esta janela é dona de uma referência no registry (`acquire`/`release`).
    @ObservationIgnored private var ownsRegistryReference = false
    /// O carregamento em andamento, para um segundo pedido esperar o mesmo em vez de começar outro.
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// Último tamanho do canvas com a restauração pronta; só um resize agenda captura.
    @ObservationIgnored private var lastCanvasContainerSize: CGSize = .zero
    @ObservationIgnored private var canvasCaptureDebounce: Task<Void, Never>?
    @ObservationIgnored private var restorationWatchdog: Task<Void, Never>?
    /// Tempo máximo tentando alcançar a posição salva antes de liberar o canvas.
    @ObservationIgnored var restorationTimeout: Duration = .seconds(2)
    /// O caminho da restauração, em nível de depuração (sem custo quando ninguém lê o registro): mostra por que uma restauração
    /// esperou o relógio em vez de confirmar a posição na hora.
    private static let restorationLog = Logger(subsystem: "com.joaocosta.Mural", category: "Restauração")
    @ObservationIgnored private var restorationSignpost: OSSignpostIntervalState?
    /// O marco "Trocar aba": da escolha da aba (`MuralTabs.activate`) até o canvas ficar pronto.
    @ObservationIgnored private var tabSwitchSignpost: OSSignpostIntervalState?
    /// Janelas abertas que o término do app espera gravar.
    @ObservationIgnored private let openSessions: OpenBoardSessions
    /// Cartões criados pelo botão nesta sessão: se ficarem vazios, são descartados.
    @ObservationIgnored private var newItemIDs: Set<UUID> = []
    /// Textos livres criados pelo botão que ainda esperam o primeiro texto: cancelar os apaga sem deixar entrada no desfazer.
    @ObservationIgnored private var newFreeTextIDs: Set<UUID> = []
    @ObservationIgnored private var folderVisibleCenters: [UUID: BoardPoint] = [:]

    init(
        route: BoardRoute,
        registry: BoardSessionRegistry,
        cleanupTransfer: (@Sendable (URL) async throws -> Void)? = nil,
        openSessions: OpenBoardSessions = .shared,
        inkDefaults: UserDefaults = AppearancePreferences.appDefaults
    ) {
        self.route = route
        // As preferências da caixa de ferramentas (cor, espessura, última ferramenta): os testes passam as próprias, para não
        // gravar nas do app.
        self.ink = InkToolbox(defaults: inkDefaults)
        self.registry = registry
        self.openSessions = openSessions
        self.cleanupTransferOperation =
            cleanupTransfer ?? { url in
                try await registry.library.cleanupTransfer(url)
            }
        switch route {
        case .library:
            self.boardID = BoardID(rawValue: UUID())
        case .welcomeDraft(let id), .saved(let id):
            self.boardID = id
        }
        self.zoom = CanvasZoomController()
        self.actions = FocusedBoardActions()
        self.actions.session = self
        zoom.onWorkspaceChange = { [weak self] state in
            self?.recordCanvas(state)
        }
        // A forma desenhada fica nas alças, fora do mural, até ser concluída; a entrada no desfazer ela ganha já ao ser solta.
        ink.onBeginShape = { [weak self] id in self?.registerShapeCreation(id) }
        ink.onCommitShape = { [weak self] stroke in self?.commitShape(stroke) }
        ink.onDiscardShape = { [weak self] id in self?.forgetShapeCreation(id) }
    }

    var title: String {
        domainSession.map { _ in workspaceTitle } ?? Self.untitledPlaceholder
    }

    var currentFolderID: UUID? {
        for destination in path.reversed() {
            if case .collection(let id) = destination { return id }
        }
        return nil
    }

    /// No mural e dentro de pasta dá para criar conteúdo; na página de um item, não.
    var acceptsNewContent: Bool {
        guard restorationPhase == .ready, canEdit else { return false }
        if case .item = path.last { return false }
        return true
    }

    /// A nota aberta na leitura, que recebe as imagens do ⌘V. Na edição quem cola é o editor.
    var noteAcceptingPastedImages: UUID? {
        guard restorationPhase == .ready, canEdit, case .item(let id)? = path.last, editingItemID != id,
            model?.item(id: id)?.kind == .text
        else { return nil }
        return id
    }

    /// Há alterações ainda não confirmadas em disco (sujas no domínio, pendentes no debounce, em voo na fila ou em rascunho).
    var hasUnsavedChanges: Bool {
        if isDirty || pendingBoard != nil || pendingWorkspace != nil || pendingWriteCount > 0 || !noteDrafts.isEmpty
            || ink.pendingShape != nil || hasPageDrafts
        {
            return true
        }
        return captionDrafts.contains { id, text in
            guard let item = model?.item(id: id) else { return false }
            return text.trimmingCharacters(in: .whitespacesAndNewlines) != (item.caption ?? "")
        }
    }

    /// Capacidade para ações que alteram o conteúdo, derivada da permissão atual do domínio.
    var canEdit: Bool {
        !isClosed && !windowCloseHandled && model?.isReadOnly == false
    }

    /// Por que colar ou soltar não faz nada neste mural, para avisar em vez de ignorar em silêncio. `nil` quando dá para editar
    /// ou quando o motivo é outro (restaurando, página de um item).
    var editRefusalMessage: String? {
        guard !isClosed, !canEdit, let model else { return nil }
        if isCopyingDraft {
            return String(
                localized: "O rascunho está sendo salvo. Aguarde terminar para adicionar conteúdo.",
                comment: "Aviso ao colar ou soltar num mural cujo rascunho está sendo salvo")
        }
        if isAwaitingCloud {
            return String(
                localized: "Este mural ainda está baixando do iCloud. Aguarde terminar para adicionar conteúdo.",
                comment: "Aviso ao colar ou soltar num mural que ainda baixa do iCloud")
        }
        return model.isReadOnly
            ? String(
                localized: "Este mural é somente leitura: não dá para adicionar conteúdo.",
                comment: "Aviso ao colar ou soltar num mural somente leitura")
            : nil
    }

    /// Pasta nova vale no mural e dentro de pastas, até o último nível permitido pelo domínio.
    var acceptsNewFolder: Bool {
        acceptsNewContent && (model?.canCreateFolder(in: currentFolderID) ?? false)
    }

    private var workspaceTitle: String {
        // Manifest is loaded with the domain session; keeping the title in the
        // workspace adapter avoids a second source of truth in the view.
        manifestName
    }

    private(set) var manifestName = BoardWindowSession.untitledPlaceholder
    /// O que a janela mostra como título até o mural carregar e trazer o nome verdadeiro.
    private static var untitledPlaceholder: String {
        String(localized: "Mural", comment: "Título provisório da janela até o mural carregar; «mural» é o quadro de cartões")
    }
    /// Datas do manifesto, lidas ao abrir o mural (a janela de informações as mostra).
    private(set) var manifestCreatedAt: Date?
    private(set) var manifestUpdatedAt: Date?

    /// O `cloud` do manifesto: `nil` num mural só deste Mac. Muda com o carregamento e com `setCloud`.
    private(set) var cloud: BoardCloudInfo?

    /// O mural veio do iCloud e ainda espera a primeira busca: o pacote é provisório e vazio, então só se pode ver, para nenhuma edição
    /// se misturar com o que vai chegar. Quem liga e desliga é a sincronização (`CloudSyncController`), pelos avisos dos coordenadores.
    private(set) var isAwaitingCloud = false

    /// O modelo só deixa ver: o mural espera o iCloud, esta pessoa só tem permissão de leitura nele, ou o rascunho está sendo
    /// copiado para o mural salvo.
    private var isViewOnly: Bool {
        #if DEBUG
        isAwaitingCloud || (cloud?.isViewOnly ?? false) || isCopyingDraft
        #else
        // Sem sincronização em Release, todo mural na biblioteca é local e editável neste Mac.
        isAwaitingCloud || isCopyingDraft
        #endif
    }

    #if DEBUG
    /// Liga ou desliga o modo "aguardando o iCloud" e põe o modelo em só leitura, ou volta ao que a permissão do `cloud` manda.
    func setAwaitingCloud(_ awaiting: Bool) {
        guard isAwaitingCloud != awaiting else { return }
        isAwaitingCloud = awaiting
        model?.isReadOnly = isViewOnly
        deactivateInkIfDrawingUnavailable()
    }
    #endif

    /// Carrega o mural uma vez só. Um pedido que chega com outro em andamento espera o mesmo carregamento: começar
    /// outro abriria mais uma referência da sessão de domínio e trocaria o modelo no meio. Acontece quando o painel da
    /// barra de menus cola num mural de uma aba de fundo no instante em que a aba é escolhida.
    func load() async {
        if let loadTask {
            await loadTask.value
            return
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.loadOnce()
        }
        loadTask = task
        await task.value
        loadTask = nil
    }

    private func loadOnce() async {
        guard model == nil, !isClosed, route != .library else { return }
        restorationPhase = .loading
        // ⌘W e reabrir na hora: a janela que saiu ainda entrega a última edição ao domínio. Ler antes traria o mural de antes, e a
        // próxima gravação daqui apagaria a edição sem conflito (a geração é relida antes de gravar).
        for other in openSessions.live where other !== self && other.boardID == boardID && other.isClosing {
            let closed = await runWithDeadline(Self.closingWaitDeadline) {
                await other.handleWindowWillClose()
                return true
            }
            guard closed != nil else {
                error = String(
                    localized: "O mural ainda está sendo gravado pela aba que fechou. Tente de novo em instantes.",
                    comment: "Erro ao abrir um mural que a aba anterior ainda está gravando")
                return
            }
        }
        do {
            let session = try await registry.acquire(route)
            ownsRegistryReference = true
            let board = await session.board
            let loadedWorkspace = await session.workspace
            let loadedGeneration = await session.generation
            let manifest = await session.manifest
            let isDirtyOnLoad = await session.isDirty
            let packageURL = await session.repository.packageURL(for: boardID)
            // A janela pode ter fechado durante as esperas acima: devolve a referência.
            guard !isClosed else {
                await releaseRegistryReference()
                return
            }

            domainSession = session
            lastPersistedBoard = isDirtyOnLoad ? nil : board
            workspace = loadedWorkspace
            readingPositions = loadedWorkspace.readingPositions
            themePalette = loadedWorkspace.themePalette
            foldOverrides = loadedWorkspace.foldOverrides
            generation = loadedGeneration
            manifestName = manifest.name
            manifestCreatedAt = manifest.createdAt
            manifestUpdatedAt = manifest.updatedAt
            cloud = manifest.cloud
            let store = BoardStore(directory: packageURL)
            let loadedModel = BoardModel(board: board, store: store, persistence: .deferred)
            // Quem só pode ver o mural recebe as mudanças (`applyMergedBoard`), mas não edita.
            loadedModel.isReadOnly = isViewOnly
            loadedModel.visibleArea = { [weak self] in
                self?.visibleBoardRect.map { BoardRect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height) }
            }
            model = loadedModel
            let initialWorkspacePath =
                pendingHistoryPath.map { Self.workspaceDestinations(from: $0, board: board) } ?? loadedWorkspace.path
            pendingHistoryPath = nil
            path = Self.destinations(from: initialWorkspacePath, board: board)
            if initialWorkspacePath != loadedWorkspace.path {
                workspace.path = initialWorkspacePath
            }
            filter = Self.filter(from: loadedWorkspace.filter, path: path, board: board)

            presentationGeneration &+= 1
            openSessions.register(self)
            restorationSignpost = MuralSignposts.restoration.beginInterval("Restaurar canvas")
            restoration.begin(CanvasRestorationToken(boardID: boardID, generation: presentationGeneration))
            restorationPhase = restoration.phase
            let hasExplicitOrigin = loadedWorkspace.contentRevision > 0 && loadedWorkspace.canvas.isAtOrigin
            let fallbackAnchor =
                hasExplicitOrigin
                ? nil
                : CanvasZoom.geometry(
                    items: board.rootItems, freeTexts: board.freeTexts, inkBounds: InkGeometry.boundingRect(of: board.ink))?.center
            zoom.configure(workspace: loadedWorkspace.canvas, fallbackAnchor: fallbackAnchor)
            error = nil
            if !isDirtyOnLoad { sweepOrphanedFiles(of: board, in: store.itemsDirectory) }
        } catch let loadError {
            error = ErrorMessage.message(for: loadError)
            restorationPhase = .loading
        }
    }

    /// Idade mínima de um arquivo sem cartão para a varredura da abertura apagá-lo; os testes a zeram.
    @ObservationIgnored var orphanFileMinimumAge = ItemImporter.orphanMinimumAge

    /// A varredura de `Items/` desta abertura, para os testes esperarem por ela.
    @ObservationIgnored private(set) var orphanSweep: Task<Void, Never>?

    /// Uma vez por abertura, tira de `Items/` os arquivos que o mural carregado não cita há mais de um dia
    /// (`ItemImporter.sweep`): o que a fila de remoção não alcançou porque o app saiu no meio ou a gravação de saída ficou presa.
    ///
    /// Só num mural que esta pessoa edita e cujo formato esta versão conhece (um formato mais novo pode citar arquivos por um
    /// campo desconhecido), aberto limpo e só nesta janela: com outra janela no mesmo mural, um arquivo segurado pelo desfazer dela
    /// pareceria sem cartão. Roda fora do Main Actor, sem atrasar a abertura.
    private func sweepOrphanedFiles(of board: Board, in itemsDirectory: URL) {
        guard board.formatVersion <= Board.currentFormatVersion else { return }
        let keeping = Set(board.items.flatMap(\.assetFileNames))
        let importer = ItemImporter(itemsDirectory: itemsDirectory)
        let minimumAge = orphanFileMinimumAge
        let registry = registry
        let boardID = boardID
        orphanSweep = Task { [weak self] in
            guard await registry.ownerCount(for: boardID) == 1, let self, !self.isClosed, self.model?.isReadOnly == false
            else { return }
            await Self.sweep(importer, keeping: keeping, minimumAge: minimumAge)
        }
    }

    @concurrent
    private nonisolated static func sweep(_ importer: ItemImporter, keeping: Set<String>, minimumAge: TimeInterval) async {
        importer.sweep(keeping: keeping, minimumAge: minimumAge)
    }

    /// Nova tentativa depois de "Mural indisponível" (ex.: arquivo momentaneamente ilegível).
    func retryLoad() async {
        guard model == nil, !isClosed else { return }
        error = nil
        await load()
    }

    func dismissError() {
        error = nil
    }

    private func releaseRegistryReference() async {
        guard ownsRegistryReference else { return }
        ownsRegistryReference = false
        // Uma sessão suja continua registrada para a próxima janela recuperar.
        _ = await registry.release(boardID)
    }

    private var canvasToken: CanvasRestorationToken {
        CanvasRestorationToken(boardID: boardID, generation: presentationGeneration)
    }

    func beginApplyingZoom() {
        guard restoration.applyZoom(for: canvasToken) else { return }
        restorationPhase = restoration.phase
    }

    func beginApplyingPosition() {
        guard restoration.applyPosition(for: canvasToken) else { return }
        restorationPhase = restoration.phase
        startRestorationWatchdog()
    }

    func confirmReady() {
        guard restoration.confirmReady(for: canvasToken) else { return }
        didBecomeReady()
    }

    private func didBecomeReady() {
        restorationPhase = restoration.phase
        if let restorationSignpost {
            MuralSignposts.restoration.endInterval("Restaurar canvas", restorationSignpost)
            self.restorationSignpost = nil
        }
        endTabSwitchSignpost()
        restorationWatchdog?.cancel()
        restorationWatchdog = nil
        lastCanvasContainerSize = zoom.viewport
    }

    /// Abre o marco "Trocar aba". Uma troca que não chegou ao fim (aba ainda carregando, erro de leitura) é fechada aqui.
    func beginTabSwitchSignpost() {
        endTabSwitchSignpost()
        tabSwitchSignpost = MuralSignposts.interaction.beginInterval("Trocar aba")
    }

    private func endTabSwitchSignpost() {
        guard let tabSwitchSignpost else { return }
        MuralSignposts.interaction.endInterval("Trocar aba", tabSwitchSignpost)
        self.tabSwitchSignpost = nil
    }

    /// Se a posição salva não for alcançada a tempo (alvo inalcançável por arredondamento,
    /// clamp diferente do ScrollView, resize contínuo), o canvas é liberado onde estiver.
    /// Só começa depois da primeira geometria real: sem layout, nada está visível.
    private func startRestorationWatchdog() {
        restorationWatchdog?.cancel()
        let expected = presentationGeneration
        let timeout = restorationTimeout
        restorationWatchdog = Task { [weak self] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard let self, !Task.isCancelled, !self.isClosed,
                self.presentationGeneration == expected,
                self.restoration.forceReady(for: self.canvasToken)
            else { return }
            Self.restorationLog.debug(
                "Relógio liberou o canvas sem confirmar o alvo \(self.restoreTarget.map { "\($0)" } ?? "nenhum", privacy: .public)")
            self.didBecomeReady()
        }
    }

    // MARK: Aba na frente ou no fundo

    /// A aba saiu da frente: grava onde o mural estava e deixa de aceitar posição até voltar. O modelo, os
    /// rascunhos de nota e a edição em andamento continuam na sessão e voltam com a aba.
    func suspendPresentation() {
        isPresentationSuspended = true
        // A forma nas alças é concluída no mural da aba que sai: a view dela sai de cena, e a aba nova não a mostraria.
        ink.commitPendingShape()
        // Antes da guarda: a aba que sai ainda carregando também deixa de ser uma troca em andamento.
        endTabSwitchSignpost()
        guard model != nil, !isClosed, restorationPhase != .loading else { return }
        isCommandSelecting = false
        isMarkingMode = false
        selectedItemIDs = []
        selectedConnectorID = nil
        if restoration.acceptsPersistence {
            recordCanvas(zoom.prepareToLeave())
        }
        // Respostas atrasadas de painéis abertos para a apresentação que saiu não valem mais.
        invalidatePresentation()
        restorationWatchdog?.cancel()
        restorationWatchdog = nil
        canvasCaptureDebounce?.cancel()
        canvasCaptureDebounce = nil
        if let restorationSignpost {
            MuralSignposts.restoration.endInterval("Restaurar canvas", restorationSignpost)
            self.restorationSignpost = nil
        }
        restoration = CanvasRestorationStateMachine()
        restorationPhase = restoration.phase
    }

    /// A aba voltou para a frente: o canvas novo restaura a posição gravada, como ao abrir o mural.
    func resumePresentation() {
        isPresentationSuspended = false
        guard model != nil, !isClosed, restorationPhase == .loading else { return }
        presentationGeneration &+= 1
        restorationSignpost = MuralSignposts.restoration.beginInterval("Restaurar canvas")
        restoration.begin(canvasToken)
        restorationPhase = restoration.phase
        zoom.configure(workspace: workspace.canvas)
    }

    func restoreCanvas(boardID callbackBoardID: BoardID, generation callbackGeneration: UInt64, metrics: CanvasScrollMetrics) {
        guard self.boardID == callbackBoardID, presentationGeneration == callbackGeneration, !isClosed else { return }
        zoom.apply(metrics)
        guard restorationPhase != .ready else {
            noteReadyCanvasGeometry(metrics)
            return
        }
        let geometry = model.flatMap { CanvasZoom.geometry(of: $0) }
        let targetCenter: CGPoint?
        // A folga do mural deixa parar numa área sem nada: reabrir ali pareceria um mural vazio, então a posição salva só vale
        // se mostrar a área dos cartões.
        if let center = workspace.canvas.logicalCenter.map({ CGPoint(x: $0.x, y: $0.y) }),
            geometry?.isInView(center: center, viewport: metrics.containerSize, zoom: zoom.zoom) != false
        {
            targetCenter = center
        } else if workspace.contentRevision > 0 && workspace.canvas.isAtOrigin {
            // O começo vale enquanto o conteúdo está nele ou depois dele (à direita e abaixo da origem, onde rolar para a frente
            // chega); com tudo antes da origem, à esquerda ou acima, a vista do começo seria uma tela vazia sem caminho à vista.
            // Mural vazio (sem geometria) abre no começo.
            let allBeforeOrigin = geometry.map { $0.bounds.maxX <= 0 || $0.bounds.maxY <= 0 } ?? false
            targetCenter = allBeforeOrigin ? geometry?.center : nil
        } else {
            targetCenter = geometry?.center
        }
        // O centro gravado é o da área útil; sem centro que valha (mural vazio, ou gravado no começo), o começo do mural, no canto
        // da área útil (`startOffset`). Refeito a cada geometria até a restauração terminar: os recuos da barra e da lista podem
        // chegar só na 2ª geometria (medido em 07/11: a 1ª vem com deslocamento 0 e sem recuos, a 2ª 15–25 ms depois). Murais
        // gravados antes de o mural passar por baixo da barra e da lista guardaram o centro da área inteira: abrem deslocados no
        // máximo meio recuo (os cartões 26 pt mais abaixo, com a barra de 52), sem migração.
        let target =
            targetCenter.map {
                CanvasWorkspaceMath.targetOffset(centering: $0, zoom: zoom.zoom, origin: zoom.canvasOrigin, in: metrics)
            } ?? metrics.startOffset(origin: zoom.canvasOrigin)
        Self.restorationLog.debug(
            """
            Geometria na fase \(String(describing: self.restorationPhase), privacy: .public): deslocamento \
            \("\(metrics.contentOffset)", privacy: .public), alvo \("\(target)", privacy: .public), conteúdo \
            \("\(metrics.contentSize)", privacy: .public), janela \("\(metrics.containerSize)", privacy: .public), margens \
            \(metrics.contentInsets.top) \(metrics.contentInsets.leading) \(metrics.contentInsets.bottom) \(metrics.contentInsets.trailing)
            """)
        if restorationPhase == .awaitingLayout {
            beginRestoring(to: target, metrics: metrics)
            return
        }
        if restorationPhase == .applyingPosition {
            if restoreTarget.map({ !Self.isApproximatelyEqual($0, target) }) ?? true {
                approach(target, metrics: metrics)
            } else if Self.isApproximatelyEqual(metrics.contentOffset, target) {
                confirmReady()
            }
        }
    }

    /// Primeira geometria real da restauração: leva o canvas ao alvo.
    private func beginRestoring(to target: CGPoint, metrics: CanvasScrollMetrics) {
        beginApplyingZoom()
        beginApplyingPosition()
        approach(target, metrics: metrics)
    }

    /// Fixa o alvo e leva o canvas até ele. O canvas recriado por `.id(tab.id)` nasce na última posição pedida (aplica o último
    /// `scrollRequest` ao ser criado), e pode já estar no alvo, também quando o alvo muda no meio da restauração (os recuos da
    /// barra e da lista chegam na 2ª geometria): o pedido de rolagem não mexeria nele, nenhuma geometria nova viria confirmar a
    /// posição, e só o watchdog liberaria o canvas, 2 s depois, com "Restaurando mural…" na tela. Perto do alvo
    /// (`restorationTolerance`), confirma na hora; senão rola e espera a geometria seguinte.
    private func approach(_ target: CGPoint, metrics: CanvasScrollMetrics) {
        restoreTarget = target
        if Self.isApproximatelyEqual(metrics.contentOffset, target) {
            confirmReady()
        } else {
            scroll(to: target)
        }
    }

    private func scroll(to point: CGPoint) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            zoom.requestScroll(to: point)
        }
    }

    /// Quanto o canvas pode parar longe do alvo e a restauração ainda valer. O centro gravado é arredondado, e o canvas recriado ao
    /// voltar a uma aba para na última posição pedida, que difere do alvo novo por esse arredondamento (2 pt, medido em 04/11): com
    /// 1 pt de tolerância nenhuma geometria nova chegava, e só o relógio de 2 s liberava o mural. Quatro pontos na tela não se veem.
    static let restorationTolerance: CGFloat = 4

    private static func isApproximatelyEqual(_ lhs: CGPoint, _ rhs: CGPoint) -> Bool {
        abs(lhs.x - rhs.x) <= restorationTolerance && abs(lhs.y - rhs.y) <= restorationTolerance
    }

    /// Com o canvas pronto, rolagens do usuário são capturadas em `.idle` e o zoom no
    /// assentamento; aqui só um resize (tamanho do viewport mudou) agenda uma captura,
    /// com debounce. Nada é gravado a cada quadro de rolagem.
    private func noteReadyCanvasGeometry(_ metrics: CanvasScrollMetrics) {
        guard metrics.containerSize != lastCanvasContainerSize else { return }
        lastCanvasContainerSize = metrics.containerSize
        canvasCaptureDebounce?.cancel()
        canvasCaptureDebounce = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard let self, !self.isClosed else { return }
            self.recordCanvas(self.zoom.confirmedWorkspace())
        }
    }

    func acceptsPersistence(for boardID: BoardID, generation: UInt64) -> Bool {
        restoration.acceptsPersistence && !isClosed && self.boardID == boardID
            && presentationGeneration == generation
    }

    func setNavigation(path: [Destination], filter: BoardFilter?) {
        guard restoration.acceptsPersistence, !isClosed, let model else { return }
        // Sair da página de um cartão em edição grava o rascunho (e descarta o novo vazio).
        if let editingItemID, !path.contains(.item(editingItemID)) {
            finishEditing()
        }
        let newPath = Self.workspaceDestinations(from: path, board: model.board)
        let newFilter = filter.flatMap { Self.workspaceFilter(from: $0, path: path, board: model.board) }
        let previousPath = self.path
        self.path = Self.destinations(from: newPath, board: model.board)
        if self.path != previousPath {
            if let id = pendingRevealItemID {
                pendingRevealItemID = nil
                revealNewCard(items: [id], freeTexts: [])
            }
            isMarkingMode = false
            selectedItemIDs = []
            selectedConnectorID = nil
            colorFilter = nil
            ink.deactivate()
            onNavigationChanged?(self.path)
        }
        self.filter = Self.filter(from: newFilter, path: self.path, board: model.board)
        let retainedItemIDs = Set(
            newPath.compactMap { destination -> UUID? in
                guard case .item(let itemID) = destination else { return nil }
                return itemID
            })
        let finalizers = readingFinalizers.filter { token, _ in
            token.navigationGeneration == navigationGeneration
                && !retainedItemIDs.contains(token.itemID)
        }
        for (token, finalizer) in finalizers {
            finalizer()
            readingFinalizers.removeValue(forKey: token)
        }
        navigationGeneration &+= 1
        restoringReadingItems = restoringReadingItems.filter {
            $0.value.navigationGeneration == navigationGeneration
        }
        updateWorkspace { workspace in
            workspace.path = newPath
            workspace.filter = newFilter
        }
    }

    /// Restaura um caminho vindo de Voltar/Avançar mesmo durante a retomada da aba (quando `restorationPhase` ainda não voltou a
    /// `.ready`) ou antes de um mural reaberto terminar o carregamento do disco.
    func applyHistoryPath(_ targetPath: [Destination]) {
        guard !isClosed else { return }
        if restoration.acceptsPersistence {
            pendingHistoryPath = nil
            if path != targetPath { setNavigation(path: targetPath, filter: nil) }
            return
        }
        guard let model else {
            pendingHistoryPath = targetPath
            return
        }
        pendingHistoryPath = nil
        let newPath = Self.workspaceDestinations(from: targetPath, board: model.board)
        let resolved = Self.destinations(from: newPath, board: model.board)
        if path != resolved {
            path = resolved
            filter = nil
            colorFilter = nil
            isMarkingMode = false
            selectedItemIDs = []
            selectedConnectorID = nil
            ink.deactivate()
            navigationGeneration &+= 1
        }
        workspace.path = newPath
    }

    /// Grava o tema próprio deste mural no estado de visualização; `nil` volta a seguir o padrão do app.
    func setThemePalette(_ name: String?) {
        updateWorkspace { $0.themePalette = name }
    }

    /// Liga ou desliga a dobra só nesta nota. Grava o valor explícito, e não "seguir o ajuste": a escolha vale mesmo quando o
    /// ajuste global diz o contrário, e continua valendo se ele mudar depois.
    func setFoldsParagraphs(_ folds: Bool, for itemID: UUID) {
        updateWorkspace { $0.foldOverrides[itemID] = folds }
    }

    func recordCanvas(_ canvas: CanvasWorkspaceState) {
        guard restoration.acceptsPersistence, !isClosed else { return }
        updateWorkspace { $0.canvas = canvas }
    }

    func recordCanvas(boardID callbackBoardID: BoardID, generation callbackGeneration: UInt64, state: CanvasWorkspaceState) {
        guard acceptsPersistence(for: callbackBoardID, generation: callbackGeneration) else { return }
        recordCanvas(state)
    }

    func captureBoardIfNeeded() {
        guard let model, !isClosed else { return }
        // Se a ligação marcada saiu do mural, tira a marcação antes de gravar.
        if let selectedConnectorID, model.board.connector(id: selectedConnectorID) == nil {
            self.selectedConnectorID = nil
        }
        // É também o único caminho do conteúdo ao disco. Com a gravação suspensa (diagrama que não foi lido), nem o que muda
        // sozinho, como a conferência das referências a arquivo, vai: o arquivo sairia sem o diagrama. Fica na memória até a
        // pessoa decidir.
        guard !model.isPersistenceSuspended else { return }
        mutationSequence &+= 1
        pendingBoard = model.board
        pendingBoardSequence = mutationSequence
        scheduleAutosave()
    }

    /// Janela fechando: interrompe o que roda em segundo plano, conclui a edição e grava o que falta.
    func prepareToClose(awaiting photoTask: Task<Void, Never>? = nil) async {
        let photoTask = photoTask ?? photoImportTask
        // Cancela já e só espera no fim: o original do iCloud Fotos pode demorar a chegar, e a edição e a última gravação não
        // podem ficar atrás dele. Cancelada, a importação não põe nada no mural (as guardas de `importPhotos` e `importFiles`).
        photoTask?.cancel()
        cancelPendingNoteImagePastes()
        contactThumbnails?.cancelAll()
        fileReferenceRefreshTask?.cancel()
        fileReferenceRefreshTask = nil
        stripPendingNoteImageMarkers()
        finishEditing()
        if let model { AudioPlaybackController.shared.stop(ownedBy: ObjectIdentifier(model)) }
        // Depois de concluir a edição e publicar as legendas (que ainda podem registrar entradas) e antes da última gravação: a
        // gravação de saída publica as legendas de novo, mas aí já não há o que mudar nem o que registrar.
        commitCaptionDrafts()
        commitPageDrafts()
        endUndoHistory()
        await flushAndPrepareToLeave()
        // `markClosed` e a saída do registro vêm depois: nenhuma cópia da importação sobra no disco.
        await photoTask?.value
        // O que mudou nessa espera ainda não foi gravado, e `markClosed` cancela a gravação agendada para ele.
        if photoTask != nil, mutationSequence != leaveFlushedSequence { await flushAndPrepareToLeave() }
    }

    // MARK: Importação e exportação

    /// Captures the destination before the system panel opens. Focus and
    /// navigation are allowed to change while the panel is visible, but they
    /// must not redirect the files to another folder or board.
    func beginFileImport(
        folderID: UUID? = nil, types: [UTType] = PasteboardImporter.importableTypes, anchor: BoardPoint? = nil,
        asContacts: Bool = false
    ) {
        guard !isClosed, !refusesImportWhileBusy() else { return }
        importContentTypes = types
        importsContacts = asContacts
        importDestination = BoardImportDestination(
            route: route,
            boardID: boardID,
            presentationEpoch: presentationEpoch,
            folderID: folderID,
            anchor: anchor ?? visibleBoardAnchor)
        isImporterPresented = true
    }

    /// Captures the same destination contract for the Photos picker. The
    /// picker may outlive the current folder view, so its result is never
    /// routed using `currentFolderID` after presentation.
    /// Devolve `false` quando não há o que abrir: janela fechada ou outra importação em curso (o aviso já foi dado).
    @discardableResult
    func beginPhotoImport(folderID: UUID? = nil) -> Bool {
        guard !isClosed, !refusesImportWhileBusy() else { return false }
        importDestination = BoardImportDestination(
            route: route,
            boardID: boardID,
            presentationEpoch: presentationEpoch,
            folderID: folderID,
            anchor: visibleBoardAnchor)
        return true
    }

    /// Invalidates callbacks belonging to a panel/session that is no longer
    /// current without coupling that decision to autosave revisions.
    /// A importação já em curso não é cancelada aqui: o destino dela foi conferido quando o seletor fechou, e o modelo continua
    /// na sessão com a aba no fundo, então o que ela copiou entra no mural mesmo assim. Só o fechamento da janela a cancela.
    func invalidatePresentation() {
        presentationEpoch = UUID()
    }

    /// A sessão é dona da tarefa: o fechamento da janela a cancela e espera, e a faixa do topo mostra o andamento.
    func startPhotoImport(_ items: [some PhotoImportSource], animation: Animation? = nil) {
        startImport { [weak self] in await self?.importPhotos(items, animation: animation) }
    }

    func startFileImport(_ urls: [URL]) {
        startImport { [weak self] in await self?.importFiles(from: urls) }
    }

    private func announceImport(_ text: String) {
        guard !isPresentationSuspended else { return }
        postAnnouncement(text)
    }

    private func startImport(_ operation: @escaping @MainActor () async -> Void) {
        // Antes, uma importação nova cancelava a anterior e jogava fora em silêncio o que ela já tinha copiado.
        guard !refusesImportWhileBusy() else { return }
        let operationID = UUID()
        photoImportOperationID = operationID
        photoImportTask = Task { @MainActor [weak self] in
            defer {
                if self?.photoImportOperationID == operationID {
                    self?.photoImportTask = nil
                    self?.photoImportOperationID = nil
                }
                self?.isCancellingImport = false
            }
            await operation()
            // O aviso sai quando a tarefa de fato parou, não no clique; o fechamento da janela também cancela e não fala.
            if Task.isCancelled, let self, !self.windowCloseHandled {
                self.announceImport(
                    String(localized: "Importação cancelada", comment: "Aviso falado quando a pessoa cancela uma importação"))
            }
        }
    }

    /// Os arquivos de um soltar que podem entrar agora: nenhum, com o aviso, se há outra importação em curso. Quem solta decide
    /// pelo resto do que veio (links, música) e só recusa o soltar inteiro quando nada pôde entrar.
    func droppedFilesAccepted(_ files: [URL]) -> [URL] {
        files.isEmpty || refusesImportWhileBusy() ? [] : files
    }

    /// Uma importação por vez: com outra em curso, avisa e devolve `true`. Recusar no começo (antes de abrir o painel) evita que a
    /// pessoa escolha arquivos que não seriam importados.
    func refusesImportWhileBusy() -> Bool {
        guard let photoImportTask else { return false }
        // Já cancelada, ela só espera o item em curso voltar: pedir para cancelar de novo não ajudaria.
        error =
            photoImportTask.isCancelled
            ? String(
                localized: "A importação anterior ainda está sendo cancelada. Espere um instante e tente de novo.",
                comment: "Aviso ao tentar importar enquanto a importação anterior termina de ser cancelada")
            : String(
                localized: "Uma importação já está em andamento. Espere ela terminar ou cancele-a antes de importar de novo.",
                comment: "Aviso ao tentar importar enquanto outra importação está em andamento")
        if let error { announceImport(error) }
        return true
    }

    /// Cancelar da faixa do topo. Tudo ou nada: o que já foi copiado é apagado e nada entra no mural, então não há entrada de
    /// desfazer pela metade nem cartão de uma seleção que a pessoa desistiu de trazer. As fotos continuam no Fotos.
    func cancelImport() {
        guard let photoImportTask, !photoImportTask.isCancelled else { return }
        photoImportTask.cancel()
        importProgress = String(
            localized: "Cancelando a importação…", comment: "Texto de progresso depois de pedir o cancelamento de uma importação")
        isCancellingImport = true
        announceImport(
            String(localized: "Cancelando a importação", comment: "Aviso falado depois de pedir o cancelamento de uma importação"))
    }

    /// Importa os arquivos escolhidos no painel; a importação inteira é uma entrada do desfazer ("Importar Arquivos").
    func importFiles(from urls: [URL]) async {
        guard let destination = importDestination else { return }
        importDestination = nil
        isImporterPresented = false
        guard destination.route == route,
            destination.boardID == boardID,
            destination.presentationEpoch == presentationEpoch,
            let model
        else {
            error = String(
                localized: "A importação foi descartada porque o mural mudou enquanto o painel estava aberto.",
                comment: "Erro de importação: o mural mudou enquanto o painel de escolher arquivos estava aberto")
            return
        }

        guard destination.folderID.map({ model.item(id: $0)?.kind == .folder }) ?? true else {
            error = String(
                localized: "A pasta selecionada não existe mais neste mural.",
                comment: "Erro de importação: a pasta de destino foi apagada enquanto a pessoa escolhia")
            return
        }

        if importsContacts {
            importsContacts = false
            if let failure = await importContactFiles(urls, destination: destination) { error = failure }
            return
        }

        let progress = String(
            localized: "Importando \(urls.count) arquivos…",
            comment: "Texto de progresso e aviso falado ao importar arquivos: o valor é a quantidade de arquivos")
        importProgress = progress
        announceImport(progress)
        defer { importProgress = nil }
        // O escopo de segurança fica aberto durante toda a cópia, que roda fora do Main Actor.
        let prepared = await SecurityScopedAccess.withAccess(to: urls) {
            await model.prepareFiles(urls, parentID: destination.folderID)
        }
        if let beforeFileImportCommit { await beforeFileImportCommit() }
        // Cancelada (pela pessoa ou pelo fechamento da janela): tudo ou nada, como nas Fotos. A troca de aba não descarta.
        guard !Task.isCancelled else {
            model.discard(prepared)
            return
        }
        guard !isClosed, boardID == destination.boardID else {
            model.discard(prepared)
            error = String(
                localized: "A importação foi descartada porque o mural mudou enquanto o painel estava aberto.",
                comment: "Erro de importação: o mural mudou enquanto o painel de escolher arquivos estava aberto")
            return
        }
        let created = model.commit(prepared, into: destination.folderID, at: destination.anchor)
        recordCreation(LocalizedStringResource("Importar Arquivos"), items: Set(created.map(\.id)))
        askForSheets(of: prepared.workbooks, folderID: destination.folderID, anchor: destination.anchor)
        // Sem cartão novo (tudo falhou, mural só para ver) o aviso de erro já fala; "concluída" contradiria.
        if !created.isEmpty {
            announceImport(String(localized: "Importação concluída", comment: "Aviso falado quando uma importação termina"))
        }
        captureBoardIfNeeded()
    }

    /// Loads selected PhotosPicker items through file-backed transfer, stages
    /// them inside the app container, then commits typed files in selection
    /// order. A failed item is reported while successful items remain usable.
    func importPhotos(_ items: [some PhotoImportSource], animation: Animation? = nil) async {
        guard !items.isEmpty, let destination = importDestination else { return }
        importDestination = nil
        isImporterPresented = false
        guard destination.route == route,
            destination.boardID == boardID,
            destination.presentationEpoch == presentationEpoch,
            let model
        else {
            error = String(
                localized: "A importação foi descartada porque o mural mudou enquanto o seletor estava aberto.",
                comment: "Erro de importação: o mural mudou enquanto o seletor de fotos estava aberto")
            return
        }
        guard destination.folderID.map({ model.item(id: $0)?.kind == .folder }) ?? true else {
            error = String(
                localized: "A pasta selecionada não existe mais neste mural.",
                comment: "Erro de importação: a pasta de destino foi apagada enquanto a pessoa escolhia")
            return
        }

        announceImport(
            String(
                localized: "Importando \(items.count) fotos",
                comment: "Aviso falado ao começar a importar fotos ou vídeos: o valor é a quantidade"))
        defer { importProgress = nil }
        let operationID = UUID()
        let stagingDirectory: URL
        do {
            stagingDirectory = try await PhotoImportStaging.directory(for: operationID)
        } catch {
            model.lastError = String(
                localized: "Não foi possível preparar a importação de Fotos.",
                comment: "Erro de importação do app Fotos; «Fotos» é o nome do app da Apple")
            return
        }
        PhotoImportCleanup.register(stagingDirectory)
        defer {
            PhotoImportCleanup.unregister([stagingDirectory])
            await TemporaryExports.removeInBackground([stagingDirectory])
        }

        var receivedFiles: [URL] = []
        receivedFiles.reserveCapacity(items.count)
        defer {
            PhotoImportCleanup.unregister(receivedFiles)
            await TemporaryExports.removeInBackground(receivedFiles)
        }
        var stagedFiles: [BoardModel.TypedFile] = []
        stagedFiles.reserveCapacity(items.count)
        var alreadyReservedBytes: Int64 = 0
        var failures: [String] = []
        failures.reserveCapacity(items.count)
        for (index, pickerItem) in items.enumerated() {
            do {
                try Task.checkCancellation()
                importProgress =
                    items.count == 1
                    ? String(localized: "Importando 1 foto…", comment: "Texto de progresso ao importar uma foto ou vídeo")
                    : String(
                        localized: "Importando \(index + 1) de \(items.count) fotos…",
                        comment: "Texto de progresso ao importar fotos: o primeiro valor é a posição da foto atual, o segundo o total")
                guard
                    let contentType = pickerItem.supportedContentTypes.first(where: {
                        ContentClassifier.kind(for: $0) == .image || ContentClassifier.kind(for: $0) == .video
                    })
                else {
                    PhotoImportDiagnostics.log.error(
                        "Item \(index + 1, privacy: .public): sem tipo de imagem ou vídeo em \(pickerItem.supportedContentTypes.map(\.identifier).joined(separator: ","), privacy: .public)"
                    )
                    failures.append(PhotoImportDiagnostics.label(forItemAt: index, reason: .unsupportedType))
                    continue
                }
                PhotoImportDiagnostics.log.info(
                    "Item \(index + 1, privacy: .public): carregando \(contentType.identifier, privacy: .public)")
                guard let loadedURL = try await pickerItem.loadFileURL() else {
                    PhotoImportDiagnostics.log.error(
                        "Item \(index + 1, privacy: .public): loadTransferable devolveu nil para \(contentType.identifier, privacy: .public)"
                    )
                    failures.append(PhotoImportDiagnostics.label(forItemAt: index, reason: .noRepresentation))
                    continue
                }
                PhotoImportCleanup.register(loadedURL)
                receivedFiles.append(loadedURL)
                let fileSize: Int64
                do {
                    fileSize = try PhotoImportCapacityPolicy.validate(
                        fileAt: loadedURL,
                        alreadyReservedBytes: alreadyReservedBytes)
                } catch let capacityError as PhotoImportCapacityError {
                    failures.append(PhotoImportCapacityPolicy.message(for: capacityError))
                    break
                }
                try Task.checkCancellation()
                let stagedURL = try await PhotoImportStaging.copy(
                    loadedURL,
                    to: stagingDirectory,
                    index: index,
                    contentTypeIdentifier: contentType.identifier)
                let kind = ContentClassifier.kind(for: contentType)
                let title =
                    kind == .video
                    ? String(localized: "Vídeo", comment: "Título padrão de um vídeo importado da Fototeca")
                    : String(localized: "Foto", comment: "Título padrão de uma foto importada da Fototeca")
                stagedFiles.append(
                    BoardModel.TypedFile(
                        url: stagedURL,
                        contentTypeIdentifier: contentType.identifier,
                        title: title))
                let (updatedReservation, overflow) = alreadyReservedBytes.addingReportingOverflow(fileSize)
                guard !overflow else {
                    failures.append(PhotoImportCapacityPolicy.message(for: .arithmeticOverflow))
                    break
                }
                alreadyReservedBytes = updatedReservation
            } catch is CancellationError {
                // Tudo ou nada (`cancelImport`): os `defer` acima apagam as cópias já recebidas e a pasta de preparo.
                return
            } catch {
                let reason = PhotoImportDiagnostics.reason(for: error)
                PhotoImportDiagnostics.log.error(
                    "Item \(index + 1, privacy: .public) falhou (\(String(describing: reason), privacy: .public)): \(PhotoImportDiagnostics.describe(error), privacy: .public) | tipos: \(pickerItem.supportedContentTypes.map(\.identifier).joined(separator: ","), privacy: .public) | \(String(describing: error), privacy: .private)"
                )
                failures.append(PhotoImportDiagnostics.label(forItemAt: index, reason: reason))
            }
        }

        guard !Task.isCancelled else { return }
        // Sem conferir `presentationEpoch`: trocar de aba durante a cópia não descarta o que já chegou (`invalidatePresentation`).
        guard !isClosed,
            boardID == destination.boardID,
            let model = self.model
        else {
            return
        }
        let prepared = await model.prepareTypedFiles(stagedFiles, parentID: destination.folderID)
        guard !Task.isCancelled else {
            model.discard(prepared)
            return
        }
        guard !isClosed, boardID == destination.boardID else {
            model.discard(prepared)
            return
        }
        let created = withAnimation(animation) {
            model.commit(prepared, into: destination.folderID, at: destination.anchor)
        }
        recordCreation(LocalizedStringResource("Importar Fotos"), items: Set(created.map(\.id)))
        if !created.isEmpty {
            announceImport(String(localized: "Importação concluída", comment: "Aviso falado quando uma importação termina"))
        }
        let allFailures = failures + prepared.failures
        if !allFailures.isEmpty {
            // As falhas anteriores já trazem o motivo no próprio texto.
            let reasons = failures.map { _ in "" } + prepared.reasons
            model.lastError = BoardModel.importFailureMessage(names: allFailures, reasons: reasons)
        }
        captureBoardIfNeeded()
    }

    /// Colar ou soltar: o conteúdo já foi lido; a cópia e a conversão rodam fora do Main
    /// Actor e o cartão entra depois, se a janela ainda for a mesma.
    /// Cada importação é uma entrada só do desfazer, mesmo com vários cartões: desfazer tira todos, e o arquivo deles fica
    /// segurado para refazer devolvê-los. Devolve `true` quando ao menos um cartão foi criado.
    @discardableResult
    func importPasted(
        _ content: PasteboardImporter.Content,
        into folderID: UUID?,
        anchor: BoardPoint? = nil,
        animation: Animation?
    ) async -> Bool {
        switch content {
        case .files, .data, .imageNeedingConversion:
            // Cópia e conversão demoram: a sessão é dona da tarefa (faixa do topo, Cancelar, fechamento da janela). Quem chamou
            // espera o fim, porque a pasta de passagem de um arquivo prometido some quando o fecho volta. Recusada, o que a
            // pessoa copiou continua na área de transferência para colar de novo.
            guard canEdit, !refusesImportWhileBusy() else { return false }
            final class ResultBox { var imported = false }
            let box = ResultBox()
            startImport { [weak self] in
                box.imported = await self?.performPastedImport(content, into: folderID, anchor: anchor, animation: animation) ?? false
                self?.importProgress = nil
            }
            let task = photoImportTask
            await task?.value
            return box.imported
        case .table, .links, .text, .nothing:
            return await performPastedImport(content, into: folderID, anchor: anchor, animation: animation)
        }
    }

    private func performPastedImport(
        _ content: PasteboardImporter.Content,
        into folderID: UUID?,
        anchor: BoardPoint?,
        animation: Animation?
    ) async -> Bool {
        guard canEdit, let model else { return false }
        let prepared: BoardModel.PreparedImport
        switch content {
        case .files(let urls):
            let progress = String(
                localized: "Importando \(urls.count) arquivos…",
                comment: "Texto de progresso e aviso falado ao importar arquivos: o valor é a quantidade de arquivos")
            importProgress = progress
            announceImport(progress)
            prepared = await model.prepareFiles(urls, parentID: folderID)
        case .data(let data, let fileExtension, let kind, let title):
            let progress = String(
                localized: "Importando \(1) arquivos…",
                comment: "Texto de progresso e aviso falado ao importar arquivos: o valor é a quantidade de arquivos")
            importProgress = progress
            announceImport(progress)
            prepared = await model.prepareData(
                data, fileExtension: fileExtension, kind: kind, title: title, parentID: folderID)
        case .imageNeedingConversion(let data):
            let progress = String(
                localized: "Importando \(1) arquivos…",
                comment: "Texto de progresso e aviso falado ao importar arquivos: o valor é a quantidade de arquivos")
            importProgress = progress
            announceImport(progress)
            guard let png = await PasteboardImporter.pngData(from: data) else {
                model.lastError = String(
                    localized: "A imagem copiada não pôde ser lida.", comment: "Erro ao colar uma imagem que não pôde ser convertida")
                return false
            }
            prepared = await model.prepareData(
                png, fileExtension: "png", kind: .image, title: NoteImageMarkup.defaultAlt, parentID: folderID)
        case .table(let read):
            return addTable(read, title: ItemKind.table.creationTitle, into: folderID, at: anchor, animation: animation)
        case .links(let drafts):
            let created = withAnimation(animation) { model.importLinks(drafts, into: folderID, at: anchor) }
            if created.isEmpty {
                model.lastError = String(
                    localized: "Nenhum dos endereços copiados pôde virar um cartão.",
                    comment: "Erro ao colar endereços da web que não viraram cartão")
            }
            recordCreation(LocalizedStringResource("Importar Links"), items: Set(created.map(\.id)))
            captureBoardIfNeeded()
            return !created.isEmpty
        case .text(let text):
            let created = withAnimation(animation) { model.importText(text, into: folderID, at: anchor) }
            if let created {
                recordCreation("Importar Texto", items: [created.id])
            } else {
                model.lastError = String(
                    localized: "O texto copiado não tem conteúdo para virar um cartão.",
                    comment: "Erro ao colar um texto vazio ou só com espaços")
            }
            captureBoardIfNeeded()
            return created != nil
        case .nothing:
            model.lastError = String(
                localized: "Não há nada copiado que o Buvard aceite. Copie texto, uma imagem, arquivos ou um endereço.",
                comment:
                    "Erro ao colar quando a área de transferência está vazia ou só tem tipos que o app não aceita; «Buvard» é o nome do app"
            )
            return false
        }
        if let beforePastedImportCommit {
            await beforePastedImportCommit()
        }
        // A troca de aba mantém a colagem em curso; o cancelamento descarta o lote inteiro.
        guard let created = commitPreparedImport(prepared, on: model, into: folderID, at: anchor, animation: animation) else {
            return false
        }
        recordCreation(LocalizedStringResource("Importar Arquivos"), items: Set(created.map(\.id)))
        askForSheets(of: prepared.workbooks, folderID: folderID, anchor: anchor)
        if !created.isEmpty {
            announceImport(String(localized: "Importação concluída", comment: "Aviso falado quando uma importação termina"))
        }
        captureBoardIfNeeded()
        return !created.isEmpty
    }

    /// Cria um cartão a partir dos pixels extraídos da imagem que continua em leitura.
    func createImageSubject(
        _ image: CGImage, source: BoardItem, presentation: ReadingPresentationToken, undoManager: UndoManager?
    ) async throws -> Bool {
        try Task.checkCancellation()
        guard let model, let undoManager else { return false }
        let epoch = presentationEpoch

        func currentSource() -> BoardItem? {
            guard canEdit, self.model === model, self.undoManager === undoManager, undoManager.isUndoRegistrationEnabled,
                !isPresentationSuspended, epoch == presentationEpoch, acceptsReadingPresentation(presentation),
                presentation.itemID == source.id, path.last == .item(source.id),
                let item = model.item(id: source.id), item.kind == .image,
                let fileName = source.fileName, item.fileName == fileName, item.parentID == source.parentID,
                item.parentID.map({ model.item(id: $0)?.kind == .folder }) ?? true
            else { return nil }
            return item
        }

        func create() async throws -> Bool {
            try Task.checkCancellation()
            guard currentSource() != nil else { return false }
            let data = await PasteboardImporter.pngData(from: image)
            try Task.checkCancellation()
            guard currentSource() != nil else { return false }
            guard let data else { throw CocoaError(.fileWriteUnknown) }

            let name = LocalizedStringResource("Recorte de imagem")
            let prepared = await model.prepareData(
                data, fileExtension: "png", kind: .image, title: String(localized: name), parentID: source.parentID)
            if let beforePastedImportCommit { await beforePastedImportCommit() }
            let current = currentSource()
            let anchor = current.map { item in
                let size = BoardLayout.size(of: item)
                return BoardPoint(x: item.position.x + size.width / 2, y: item.position.y + size.height / 2)
            }
            guard
                let created = commitPreparedImport(
                    prepared, on: model, into: source.parentID, at: anchor, animation: nil, destinationIsCurrent: current != nil)
            else {
                try Task.checkCancellation()
                return false
            }
            guard let item = created.first else { throw CocoaError(.fileWriteUnknown) }
            recordCreation(name, items: [item.id], reveals: false)
            captureBoardIfNeeded()
            announceImport(String(localized: "Importação concluída", comment: "Aviso falado quando uma importação termina"))
            return true
        }

        guard currentSource() != nil, !refusesImportWhileBusy() else { return false }
        final class ResultBox { var result: Result<Bool, any Error> = .success(false) }
        let box = ResultBox()
        startImport {
            defer { self.importProgress = nil }
            do { box.result = .success(try await create()) } catch { box.result = .failure(error) }
        }
        let task = photoImportTask
        await withTaskCancellationHandler {
            await task?.value
        } onCancel: {
            task?.cancel()
        }
        return try box.result.get()
    }

    private func commitPreparedImport(
        _ prepared: BoardModel.PreparedImport, on model: BoardModel, into folderID: UUID?, at anchor: BoardPoint?,
        animation: Animation?, destinationIsCurrent: Bool = true
    ) -> [BoardItem]? {
        guard !Task.isCancelled, canEdit, self.model === model, destinationIsCurrent else {
            model.discard(prepared)
            return nil
        }
        return withAnimation(animation) { model.commit(prepared, into: folderID, at: anchor) }
    }

    // MARK: Imagens coladas em notas

    /// Grava uma imagem colada em `Items/`. Os testes trocam para decidir quando a gravação termina.
    @ObservationIgnored var storeNoteImage: (NoteImagePaste.Source, BoardModel) async -> NoteAttachment? = {
        source, model in
        await NoteImagePaste.store(source, with: model)
    }

    /// Pausa o commit de uma importação preparada para conferir a permissão logo antes de inserir.
    @ObservationIgnored var beforePastedImportCommit: (() async -> Void)?

    /// Pausa a importação de arquivos depois da cópia e antes de pôr os cartões; os testes a usam para cancelar no meio.
    @ObservationIgnored var beforeFileImportCommit: (() async -> Void)?

    /// Acompanha a gravação de imagens coladas na nota em edição e aplica o Markdown final.
    /// No fechamento da janela, tarefas em voo são canceladas e seus marcadores provisórios são removidos antes da última gravação.
    @discardableResult
    func startNoteImagePaste(
        _ pending: [(token: UUID, source: NoteImagePaste.Source)],
        for itemID: UUID,
        replaceInEditor: @escaping @MainActor (UUID, String) -> Bool
    ) -> Task<Void, Never>? {
        guard !pending.isEmpty, !isClosed else { return nil }
        let operationID = UUID()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.pendingNoteImageTasks.removeValue(forKey: operationID) }
            let attachments = await self.prepareNoteImages(pending.map(\.source), for: itemID)
            guard !Task.isCancelled, !self.isClosed else { return }
            for (index, entry) in pending.enumerated() {
                let markdown =
                    attachments.indices.contains(index)
                    ? attachments[index].map { NoteImageMarkup.line(fileName: $0.fileName) } ?? "" : ""
                if !replaceInEditor(entry.token, markdown) {
                    self.replacePendingImage(entry.token, with: markdown, in: itemID)
                }
            }
        }
        pendingNoteImageTasks[operationID] = task
        return task
    }

    private func cancelPendingNoteImagePastes() {
        for task in pendingNoteImageTasks.values { task.cancel() }
        pendingNoteImageTasks.removeAll()
    }

    /// Remove marcadores provisórios `mural-colando:` de rascunhos abertos e de notas já gravadas antes do encerramento da janela.
    private func stripPendingNoteImageMarkers() {
        for (itemID, var draft) in noteDrafts {
            if let cleaned = NoteImageMarkup.removingPendingLines(from: draft.text) {
                draft.text = cleaned
                noteDrafts[itemID] = draft
            }
        }
        guard let model, !model.isReadOnly else { return }
        var changed = false
        for item in model.board.items where item.kind == .text {
            guard let text = item.text, let cleaned = NoteImageMarkup.removingPendingLines(from: text) else { continue }
            model.updateNote(item.id, title: item.title, text: cleaned)
            changed = true
        }
        if changed { captureBoardIfNeeded() }
    }

    /// Grava as imagens coladas e as liga à nota. Se a janela fechou ou a apresentação mudou no
    /// meio, descarta tudo e devolve `nil` para cada imagem.
    ///
    /// O anexo não entra no desfazer do mural: ele acompanha o texto da nota, que tem o desfazer do próprio editor. Tirar a
    /// marcação da imagem do texto faz a nota soltar o anexo ao gravar, e o arquivo vai para a fila de remoção.
    func prepareNoteImages(_ sources: [NoteImagePaste.Source], for itemID: UUID) async -> [NoteAttachment?] {
        guard let model, !isClosed else { return sources.map { _ in nil } }
        let epoch = presentationEpoch
        var stored: [NoteAttachment?] = []
        for source in sources {
            guard !isClosed, !Task.isCancelled, presentationEpoch == epoch else { break }
            stored.append(await storeNoteImage(source, model))
        }
        guard !isClosed, !Task.isCancelled, presentationEpoch == epoch else {
            for attachment in stored.compactMap({ $0 }) { model.discardNoteImage(attachment) }
            return sources.map { _ in nil }
        }
        var result: [NoteAttachment?] = []
        var addedFiles: [String] = []
        for attachment in stored {
            if let attachment, model.addNoteAttachment(attachment, to: itemID) {
                result.append(attachment)
                addedFiles.append(attachment.fileName)
            } else {
                if let attachment { model.discardNoteImage(attachment) }
                result.append(nil)
            }
        }
        // Mantém os arquivos recém-colados protegidos enquanto a nota segue em edição (possibilidade de ⇧⌘Z).
        if editingItemID == itemID, !addedFiles.isEmpty {
            let beforeCount = editingHeldFiles.count
            editingHeldFiles.formUnion(addedFiles)
            if editingHeldFiles.count != beforeCount { refreshHeldFiles() }
        }
        captureBoardIfNeeded()
        if result.contains(where: { $0 == nil }) {
            model.lastError = String(localized: "A imagem colada não pôde ser lida.", comment: "Erro ao colar uma imagem numa nota")
        }
        return result
    }

    /// Troca o marcador provisório pelo Markdown final, no rascunho da nota ou, sem rascunho,
    /// no texto gravado. Serve quando o editor fechou antes de a imagem ficar pronta.
    func replacePendingImage(_ token: UUID, with markdown: String, in itemID: UUID) {
        if var draft = noteDrafts[itemID] {
            if let text = NoteImageMarkup.replacingPending(token, with: markdown, in: draft.text) {
                draft.text = text
                noteDrafts[itemID] = draft
            }
            return
        }
        guard let model, let item = model.item(id: itemID), item.kind == .text,
            let text = NoteImageMarkup.replacingPending(token, with: markdown, in: item.text ?? "")
        else { return }
        model.updateNote(itemID, title: item.title, text: text)
        captureBoardIfNeeded()
    }

    /// ⌘V com a página da nota aberta e sem editar: grava as imagens e acrescenta tudo ao fim do corpo.
    func appendImages(_ pieces: [NoteImagePaste.Piece], toNote itemID: UUID) async {
        guard let model, !isClosed, model.item(id: itemID)?.kind == .text else { return }
        var sources: [NoteImagePaste.Source] = []
        for case .image(let source) in pieces { sources.append(source) }
        let attachments = await prepareNoteImages(sources, for: itemID)
        guard !isClosed, let item = model.item(id: itemID), item.kind == .text else { return }
        var blocks: [String] = []
        var next = attachments.makeIterator()
        for piece in pieces {
            switch piece {
            case .text(let text):
                let trimmed = text.trimmingCharacters(in: .newlines)
                if !trimmed.isEmpty { blocks.append(trimmed) }
            case .image:
                if let attachment = next.next() ?? nil {
                    blocks.append(NoteImageMarkup.line(fileName: attachment.fileName))
                }
            }
        }
        guard !blocks.isEmpty else { return }
        let body = item.text ?? ""
        let addition = NoteImageMarkup.insertion(
            of: [blocks.joined(separator: "\n\n")], after: body[...], before: "")
        model.updateNote(itemID, title: item.title, text: body + addition)
        captureBoardIfNeeded()
    }

    // MARK: Música

    /// Tocador do Apple Music; os testes trocam por um com a ponte falsa.
    @ObservationIgnored var musicPlayback: MusicPlayback = .shared

    // MARK: Calendário

    /// Ponte com o app Calendário; os testes trocam por uma versão falsa.
    @ObservationIgnored var calendar: any CalendarProviding = CalendarCenter.shared

    // MARK: Lembretes

    /// Ponte com o app Lembretes; os testes trocam por uma versão falsa.
    @ObservationIgnored var reminders: any RemindersProviding = RemindersCenter.shared
    /// O contador de mudanças do app Lembretes na última conferência: sem aviso novo, o mural reaparecer não precisa reler.
    @ObservationIgnored private var checkedReminderChanges: Int?
    /// O contador de mudanças do Calendário na última conferência.
    @ObservationIgnored var checkedCalendarChanges: Int?
    /// Uma passagem de conferência por vez, por app (ver `SystemSyncGate`).
    @ObservationIgnored let reminderGate = SystemSyncGate()
    @ObservationIgnored let calendarGate = SystemSyncGate()

    /// O app Lembretes avisou alguma mudança depois da última conferência.
    var hasUncheckedReminderChanges: Bool { checkedReminderChanges != reminders.changeCount }

    /// Cria um cartão para cada lembrete, na pasta aberta ou no mural.
    @discardableResult
    func addReminders(_ snapshots: [ReminderSnapshot]) -> [UUID] {
        addReminders(snapshots, into: currentFolderID)
    }

    /// Cria um cartão para cada lembrete na pasta pedida (a de quando a folha abriu), com uma entrada de desfazer só.
    @discardableResult
    func addReminders(_ snapshots: [ReminderSnapshot], into folderID: UUID?) -> [UUID] {
        guard acceptsNewContent, let model, !snapshots.isEmpty else { return [] }
        // A pasta guardada ao abrir a folha pode ter sido apagada (por outro Mac) enquanto ela estava aberta: vai para a raiz.
        let parentID = folderID.flatMap { id in model.item(id: id)?.kind == .folder ? id : nil }
        let created = model.addReminders(snapshots, into: parentID, anchor: visibleBoardAnchor)
        recordCreation(LocalizedStringResource("Adicionar Lembretes"), items: Set(created.map(\.id)))
        captureBoardIfNeeded()
        return created.map(\.id)
    }

    /// Volta ao app (`didBecomeActive`): relê SEMPRE, porque o aviso do app Lembretes pode ter se perdido com o app no fundo.
    func refreshRemindersOnAppActivation() async { await refreshReminders() }

    /// Troca de aba: relê só se o app avisou mudança desde a última conferência; o contador é do provedor compartilhado e não se
    /// perde com a aba no fundo. Voltar ao app usa `refreshRemindersOnAppActivation`, que relê sempre.
    func refreshRemindersOnReturn() async {
        guard hasUncheckedReminderChanges else { return }
        await refreshReminders()
    }

    /// Confere cada cartão de lembrete com o app Lembretes e atualiza o que mudou ou sumiu. Uma passagem por vez (`SystemSyncGate`).
    func refreshReminders() async {
        await reminderGate.run { await performReminderRefresh() }
    }

    private func performReminderRefresh() async {
        guard let model, !isClosed else { return }
        let seenChanges = reminders.changeCount
        let epoch = presentationEpoch
        // Lembrete importado não está ligado ao app Lembretes: fica com o último estado e não conta como apagado.
        let items = model.reminderItems.compactMap { item in item.reminder.flatMap { $0.isDetached ? nil : (item.id, $0) } }
        var changed = false
        for (index, (id, read)) in items.enumerated() {
            let lookup = await reminders.lookup(read)
            guard !isClosed, presentationEpoch == epoch else { return }
            // O cartão pode ter mudado durante a consulta (concluído pela pessoa, outra passagem): resultado velho não vale.
            if model.item(id: id)?.reminder == read {
                switch lookup {
                case .found(let snapshot):
                    if model.updateReminder(id, with: snapshot) { changed = true }
                case .missing:
                    if read.isMissing == false {
                        model.markReminderMissing(id)
                        changed = true
                    }
                case .unavailable:
                    break
                }
            }
            if items.count > SystemSyncGate.yieldsAbove, index % SystemSyncGate.batchSize == SystemSyncGate.batchSize - 1 {
                await Task.yield()
            }
        }
        // Só ao terminar: uma passagem interrompida pela troca de aba deixa o aviso por conferir, e a volta à aba relê.
        checkedReminderChanges = seenChanges
        if changed { captureBoardIfNeeded() }
    }

    /// Marca ou desmarca o lembrete como concluído no app Lembretes e no cartão.
    func toggleReminder(_ itemID: UUID) async {
        guard let model, !isClosed, let snapshot = model.item(id: itemID)?.reminder, !snapshot.isDetached else { return }
        let epoch = presentationEpoch
        do {
            let updated = try await reminders.setCompleted(!snapshot.isCompleted, for: snapshot)
            guard !isClosed, presentationEpoch == epoch else { return }
            model.updateReminder(itemID, with: updated)
        } catch {
            guard !isClosed, presentationEpoch == epoch else { return }
            model.lastError = String(
                localized: "Não foi possível marcar o lembrete no app Lembretes.",
                comment: "Erro ao marcar um lembrete como feito; «Lembretes» é o nome do app da Apple")
            // Sem gravar, o cartão tem de mostrar o que o app Lembretes tem agora (ele pode ter mudado ou sumido).
            await refreshReminders()
        }
        captureBoardIfNeeded()
    }

    /// Abre o app Lembretes a partir de um lembrete associado a este Mac.
    func openReminder(_ itemID: UUID) {
        guard let snapshot = model?.item(id: itemID)?.reminder, !snapshot.isDetached else { return }
        reminders.open(snapshot)
    }

    // MARK: Edição de notas e post-its

    /// Cria um card de texto, post-it ou tabela vazio na pasta aberta (ou no mural) e abre a
    /// página dele já editando. O texto e o post-it que ficarem vazios ao concluir são descartados.
    @discardableResult
    func createCard(_ kind: ItemKind) -> UUID? {
        guard acceptsNewContent, let model, [.text, .sticky, .table, .plot].contains(kind),
            kind != .plot || NumberKitAccess.isUnlocked
        else { return nil }
        let folderID = currentFolderID
        let anchor = cardCreationAnchor(for: kind)
        if kind == .table || kind == .plot {
            let created =
                kind == .table
                ? model.addTable(TableImport(table: .blank()), title: kind.creationTitle, into: folderID, at: anchor)
                : model.addPlot(.starter, title: kind.creationTitle, into: folderID, at: anchor)
            guard let item = created else { return nil }
            // Vazios, estes já são cartões que se veem: entram no desfazer agora, e não quando a edição acaba.
            recordCreation(kind == .table ? "Nova Tabela" : "Nova Função", items: [item.id], reveals: false)
            captureBoardIfNeeded()
            openNewCard(item.id)
            return item.id
        }
        let item =
            kind == .text
            ? model.createNote(into: folderID, anchor: anchor)
            : model.createSticky(into: folderID, at: folderID.flatMap { folderVisibleCenters[$0] }, anchor: anchor)
        newItemIDs.insert(item.id)
        captureBoardIfNeeded()
        openNewCard(item.id)
        beginEditing(item.id)
        return item.id
    }

    /// Abre a página do cartão recém-criado por cima da pasta em que ele nasceu.
    private func openNewCard(_ itemID: UUID) {
        let folders = path.filter {
            if case .collection = $0 { return true }
            return false
        }
        setNavigation(path: folders + [.item(itemID)], filter: nil)
    }

    /// Cria um texto livre diretamente no mural e deixa a edição para a folha da interface.
    @discardableResult
    func createFreeText() -> UUID? {
        guard acceptsNewContent, path.isEmpty, let model else { return nil }
        let freeText = model.createFreeText(anchor: visibleBoardAnchor)
        newFreeTextIDs.insert(freeText.id)
        captureBoardIfNeeded()
        // O texto nasce já com o quadro do tamanho padrão: o mural vai até ele agora, não só quando a pessoa digita a primeira letra.
        revealNewCard(items: [], freeTexts: [freeText.id])
        return freeText.id
    }

    /// Grava o texto. O primeiro texto de um texto livre novo é o que põe a criação no desfazer, já com ele.
    func updateFreeText(_ freeTextID: UUID, text: String) {
        guard !isClosed, model?.updateFreeText(freeTextID, text: text) == true else { return }
        growFreeTextToFit(freeTextID)
        if newFreeTextIDs.remove(freeTextID) != nil {
            recordCreation("Novo Texto", freeTexts: [freeTextID], reveals: false)
        }
        captureBoardIfNeeded()
    }

    func moveFreeText(_ freeTextID: UUID, to position: BoardPoint) {
        guard !isClosed, recordUndo("Mover", freeTexts: [freeTextID], { model?.moveFreeText(freeTextID, to: position) == true })
        else { return }
        captureBoardIfNeeded()
    }

    /// Grava o tamanho de um texto livre; `nil` devolve o quadrado padrão. A altura nunca fica menor que a do texto.
    func resizeFreeText(_ freeTextID: UUID, to size: BoardSize?) {
        guard !isClosed,
            recordUndo(
                "Mudar Tamanho", freeTexts: [freeTextID],
                {
                    let resized = model?.resizeFreeText(freeTextID, to: size) == true
                    return growFreeTextToFit(freeTextID) || resized
                })
        else { return }
        captureBoardIfNeeded()
    }

    /// Grava posição e tamanho de um texto livre numa só alteração, quando a pessoa arrasta um canto que não é o de baixo à direita.
    func resizeFreeText(_ freeTextID: UUID, to size: BoardSize?, at origin: BoardPoint) {
        guard !isClosed,
            recordUndo(
                "Mudar Tamanho", freeTexts: [freeTextID],
                {
                    let resized = model?.resizeFreeText(freeTextID, to: size, at: origin) == true
                    return growFreeTextToFit(freeTextID) || resized
                })
        else { return }
        captureBoardIfNeeded()
    }

    /// Alinha as linhas de um texto livre à esquerda, ao centro ou à direita, com desfazer.
    func setFreeTextAlignment(_ freeTextID: UUID, _ alignment: BoardFreeText.Alignment) {
        guard !isClosed,
            recordUndo("Alinhamento", freeTexts: [freeTextID], { model?.setFreeTextAlignment(freeTextID, to: alignment) == true })
        else { return }
        captureBoardIfNeeded()
    }

    /// A letra do texto livre não encolhe: se o texto pede mais altura que a caixa, a caixa cresce para baixo, sem mudar a largura.
    /// Nunca diminui sozinha (a altura a mais é escolha da pessoa).
    @discardableResult
    private func growFreeTextToFit(_ freeTextID: UUID) -> Bool {
        guard let model, let freeText = model.freeText(id: freeTextID) else { return false }
        let shown = BoardLayout.size(of: freeText)
        let needed = min(BoardFreeTextView.fittedHeight(of: freeText.text, width: shown.width), BoardLayout.maximumFreeTextSize.height)
        guard needed > shown.height else { return false }
        return model.resizeFreeText(freeTextID, to: BoardSize(width: shown.width, height: needed))
    }

    func placeInFolder(_ itemID: UUID, at position: BoardPoint) {
        guard !isClosed, let model else { return }
        recordUndo("Mover", items: [itemID]) { model.placeInFolder(itemID, at: position) }
        captureBoardIfNeeded()
    }

    /// Apaga o texto livre, com desfazer. O texto novo cancelado (ou deixado vazio) sai sem deixar entrada.
    func deleteFreeText(_ freeTextID: UUID) {
        guard !isClosed else { return }
        let deleted =
            newFreeTextIDs.remove(freeTextID) != nil
            ? model?.deleteFreeText(freeTextID) == true
            : recordUndo("Apagar Texto", freeTexts: [freeTextID]) { model?.deleteFreeText(freeTextID) == true }
        guard deleted else { return }
        captureBoardIfNeeded()
    }

    /// Cria uma pasta na pasta aberta (ou solta no mural) e permanece no nível atual, revelando o cartão novo se precisar.
    /// Na página de um item ou no último nível de pastas nada é criado.
    @discardableResult
    func createFolder(named name: String) -> UUID? {
        guard restoration.acceptsPersistence, !isClosed, acceptsNewFolder, let model else { return nil }
        let folder: BoardItem
        if let parentID = currentFolderID {
            guard let created = model.createFolder(named: name, into: parentID) else { return nil }
            folder = created
        } else {
            folder = model.createFolder(named: name, anchor: cardCreationAnchor(for: .folder))
        }
        recordCreation("Nova Pasta de Cartões", items: [folder.id])
        captureBoardIfNeeded()
        return folder.id
    }

    /// Colar na janela mantém a pasta, a âncora e a entrada própria de desfazer.
    func importPastedText(_ text: String, into folderID: UUID?, at anchor: BoardPoint? = nil) {
        guard canEdit, let model else { return }
        if let item = model.importText(text, into: folderID, at: anchor) {
            recordCreation("Colar no Mural", items: [item.id])
        } else {
            model.lastError = String(
                localized: "O texto colado não tem conteúdo para virar um cartão.",
                comment: "Erro ao colar um texto vazio ou só com espaços no mural")
        }
        captureBoardIfNeeded()
    }

    /// Centro da área útil (sem a barra e a lista por cima), em coordenadas lógicas do mural, para o cartão novo, a colagem e
    /// a importação abertas por um painel do sistema. Com a barra de criar à mostra, o centro do que ela deixa livre: meia faixa
    /// dela acima do meio.
    var visibleBoardAnchor: BoardPoint? {
        guard zoom.zoom > 0, !zoom.usableRect.isEmpty else { return nil }
        let center = CanvasWorkspaceMath.logicalCenter(of: zoom.metrics, zoom: zoom.zoom, origin: zoom.canvasOrigin)
        let creationBar = acceptsNewContent ? MinimapOverlay.creationBarClearance / 2 / zoom.zoom : 0
        return BoardPoint(x: center.x, y: center.y - creationBar)
    }

    private func cardCreationAnchor(for kind: ItemKind) -> BoardPoint? {
        let visibleAnchor = visibleBoardAnchor
        guard let anchor = visibleAnchor, BoardGridPreference.isEnabled else { return visibleAnchor }
        return BoardGrid.alignedCreationAnchor(anchor, for: kind)
    }

    /// A área útil em pontos do mural: sem a barra da janela, a lista e, à mostra, a barra de criar por cima. O cartão novo nasce
    /// inteiro nela quando há vaga (`BoardModel.visibleArea`) e o mural rola até ele quando não cabe (`revealNewCard`).
    var visibleBoardRect: CGRect? {
        guard zoom.zoom > 0, !zoom.usableRect.isEmpty else { return nil }
        var rect = CanvasRenderCulling.logicalVisibleRect(
            zoom.usableRect.offsetBy(dx: -zoom.canvasOrigin.x, dy: -zoom.canvasOrigin.y), zoom: zoom.zoom)
        if acceptsNewContent { rect.size.height = max(0, rect.height - MinimapOverlay.creationBarClearance / zoom.zoom) }
        return rect.isEmpty ? nil : rect
    }

    /// O ponto do mural sob um soltar, medido no quadro do `boardContent` (`CanvasScrollMetrics.contentPoint(atLocal:)`).
    func dropAnchor(localPoint: CGPoint) -> BoardPoint {
        let point = CanvasWorkspaceMath.logicalPoint(local: localPoint, in: zoom.metrics, zoom: zoom.zoom, origin: zoom.canvasOrigin)
        return BoardPoint(x: point.x, y: point.y)
    }

    func recordCollectionVisibleCenter(_ folderID: UUID, visibleRect: CGRect) {
        guard visibleRect.width > 0, visibleRect.height > 0 else { return }
        folderVisibleCenters[folderID] = BoardPoint(x: visibleRect.midX, y: visibleRect.midY)
    }

    func beginEditing(_ itemID: UUID) {
        guard !isPromoting else { return refuseEditDuringPromotion() }
        guard canEdit, let item = model?.item(id: itemID), item.kind == .text || item.kind == .sticky else { return }
        if let editingItemID, editingItemID != itemID {
            finishEditing()
        }
        editingItemID = itemID
        editingHeldFiles = Set(item.assetFileNames)
        refreshHeldFiles()
    }

    /// Rascunho em andamento ou, sem ele, o conteúdo gravado do cartão.
    func noteDraft(for itemID: UUID) -> NoteDraft {
        noteDrafts[itemID] ?? model?.item(id: itemID).map(NoteDraft.init(item:)) ?? NoteDraft()
    }

    /// Guarda o rascunho e, depois de uma pausa na digitação, leva-o ao mural sem sair da edição: se o app cair, o cartão não
    /// fica vazio. O rascunho continua sendo o texto sob o cursor (e a base da junção com o iCloud), e a gravação não deixa
    /// entrada de desfazer, como a conclusão: o ⌘Z segue desfazendo a edição inteira.
    func setNoteDraft(_ draft: NoteDraft, for itemID: UUID) {
        // Com o rascunho virando mural salvo, o texto novo ficaria só nesta janela, que fecha ao fim: recusa com aviso.
        guard !isPromoting else { return refuseEditDuringPromotion() }
        if noteDrafts[itemID] == nil, let item = model?.item(id: itemID) { noteDraftOrigins[itemID] = NoteDraft(item: item) }
        if editingItemID == itemID, let item = model?.item(id: itemID), !item.assetFileNames.isEmpty {
            let before = editingHeldFiles.count
            editingHeldFiles.formUnion(item.assetFileNames)
            if editingHeldFiles.count != before { refreshHeldFiles() }
        }
        noteDrafts[itemID] = draft
        noteDraftSave?.cancel()
        noteDraftSave = Task { [weak self] in
            do { try await Task.sleep(for: Self.noteDraftSavePause) } catch { return }
            guard let self, !Task.isCancelled, !self.isClosed else { return }
            self.noteDraftSave = nil
            self.saveNoteDraftsKeepingEditing()
        }
    }

    /// A gravação da pausa na digitação: cada rascunho vai ao mural e continua aberto.
    private func saveNoteDraftsKeepingEditing() {
        for (itemID, draft) in Array(noteDrafts) {
            // Nota que deixou de citar uma imagem espera a conclusão, como antes: gravar agora soltaria o arquivo, e o desfazer do
            // editor (que segue valendo durante a edição) devolveria a marcação sem a imagem.
            if let attachments = model?.item(id: itemID)?.attachments, !attachments.isEmpty {
                let cited = NoteImageMarkup.references(in: draft.text)
                let dropsOne = attachments.contains { attachment in
                    attachment.isCard
                        ? !(attachment.cardID.map(cited.cardIDs.contains) ?? false) : !cited.fileNames.contains(attachment.fileName)
                }
                if dropsOne { continue }
            }
            commitNoteDraft(for: itemID, keepingDraft: true)
        }
    }

    /// Grava o rascunho e sai da edição. Cartão criado pelo botão que ficou vazio é apagado.
    @discardableResult
    func finishEditing() -> Bool {
        guard let itemID = editingItemID else { return true }
        guard commitNoteDraft(for: itemID) else {
            editingItemID = nil
            editingHeldFiles = []
            refreshHeldFiles()
            if noteDrafts[itemID] != nil { draftNeedingCopyItemIDs.insert(itemID) }
            let message =
                model?.isReadOnly == true
                ? String(
                    localized: "O mural está em modo somente leitura. O rascunho foi mantido nesta janela; copie-o antes de fechar.",
                    comment: "Aviso ao sair da edição de uma nota que não pôde ser gravada")
                : String(
                    localized:
                        "O cartão não está mais disponível para edição. O rascunho foi mantido nesta janela; copie-o antes de fechar.",
                    comment: "Aviso ao sair da edição de uma nota cujo cartão sumiu")
            if let model {
                model.lastError = message
            } else {
                error = message
            }
            return false
        }
        editingItemID = nil
        editingHeldFiles = []
        refreshHeldFiles()
        draftNeedingCopyItemIDs.remove(itemID)
        noteDraftSave?.cancel()
        noteDraftSave = nil
        // A criação pelo botão entra no desfazer só agora, com o que foi escrito: o cartão que ficou vazio sai sem deixar entrada.
        if newItemIDs.remove(itemID) != nil, let item = model?.item(id: itemID) {
            if item.isBlank {
                removeItem(itemID)
            } else {
                recordCreation(item.kind == .sticky ? "Nova Nota Adesiva" : "Nova Nota", items: [itemID])
                // A página do cartão ainda está no caminho: o mural só aparece depois que ela fecha (`setNavigation`).
                if !path.isEmpty { pendingRevealItemID = itemID }
            }
        }
        return true
    }

    /// Publica todos os rascunhos no mural, sem sair da edição.
    func commitNoteDrafts() {
        for itemID in Array(noteDrafts.keys) {
            guard !commitNoteDraft(for: itemID) else {
                draftNeedingCopyItemIDs.remove(itemID)
                continue
            }
            if noteDrafts[itemID] != nil { draftNeedingCopyItemIDs.insert(itemID) }
            let message =
                model?.isReadOnly == true
                ? String(
                    localized:
                        "O mural está em modo somente leitura. Os rascunhos não gravados foram mantidos nesta janela; copie-os antes de fechar.",
                    comment: "Aviso quando os rascunhos de notas não puderam ser gravados num mural somente leitura")
                : String(
                    localized:
                        "O cartão não está mais disponível para edição. Os rascunhos não gravados foram mantidos nesta janela; copie-os antes de fechar.",
                    comment: "Aviso quando os rascunhos de notas não puderam ser gravados porque um cartão sumiu")
            if let model {
                model.lastError = message
            } else {
                error = message
            }
        }
    }

    /// - Parameter keepingDraft: a gravação da pausa na digitação: o texto vai ao mural e a edição continua com o rascunho.
    @discardableResult
    private func commitNoteDraft(for itemID: UUID, keepingDraft: Bool = false) -> Bool {
        guard let draft = noteDrafts[itemID] else {
            // Mesmo sem rascunho pendente, ao concluir a edição reconcilia anexos que possam ter ficado sem citação no texto.
            if !keepingDraft, let model, !model.isReadOnly, model.reconcileNoteAttachments(for: itemID) {
                captureBoardIfNeeded()
            }
            return true
        }
        guard let model, let item = model.item(id: itemID) else { return false }
        guard !model.isReadOnly else { return false }
        switch item.kind {
        case .text: model.updateNote(itemID, title: draft.title, text: draft.text)
        case .sticky: model.updateSticky(itemID, text: draft.text, color: draft.color)
        default: return false
        }
        if !keepingDraft {
            noteDrafts.removeValue(forKey: itemID)
            noteDraftOrigins.removeValue(forKey: itemID)
        }
        captureBoardIfNeeded()
        return true
    }

    /// Junta os rascunhos retidos, com separadores, para uma única cópia de recuperação.
    var draftTextToCopy: String? {
        let texts = draftNeedingCopyItemIDs.sorted { $0.uuidString < $1.uuidString }
            .compactMap(draftTextToCopy(for:))
        guard !texts.isEmpty else { return nil }
        return texts.joined(separator: "\n\n---\n\n")
    }

    /// Inclui também edições iniciadas enquanto a gravação de saída estava em andamento.
    var allNoteDraftText: String? {
        let texts = noteDrafts.keys.sorted { $0.uuidString < $1.uuidString }.compactMap { id -> String? in
            guard let draft = noteDrafts[id] else { return nil }
            return String(
                localized: "Título: \(draft.title)\nTexto: \(draft.text)\nCor: \(draft.color.displayName)",
                comment: "Texto de resgate de uma nota não gravada: o título, o texto e o nome da cor da nota adesiva, cada um numa linha")
        }
        return texts.isEmpty ? nil : texts.joined(separator: "\n\n---\n\n")
    }

    func draftTextToCopy(for itemID: UUID) -> String? {
        guard draftNeedingCopyItemIDs.contains(itemID), let draft = noteDrafts[itemID] else { return nil }
        let text = [draft.title, draft.text].filter { !$0.isEmpty }.joined(separator: "\n\n")
        return text.isEmpty ? nil : text
    }

    /// Dá para começar uma cópia: nenhuma outra está sendo preparada, salva ou concluída.
    var canBeginSaveCopy: Bool {
        exportTask == nil && exportTransfer == nil && exportDocument == nil
            && !isExporterPresented && !isFinishingExport && model != nil && !isClosed
            && exportProgress == nil && !fileExport.isRendering && fileExport.document == nil
    }

    /// Abre a folha de opções da cópia; o painel de salvar só vem depois de "Continuar…".
    func presentSaveCopyOptions() {
        guard canBeginSaveCopy else { return }
        isSaveCopyOptionsPresented = true
    }

    /// Prepara a cópia para enviar a outras pessoas. `includeLocation` mantém a localização de fotos e vídeos.
    func beginSaveCopy(includeLocation: Bool = false) {
        guard canBeginSaveCopy else { return }
        isPreparingExport = true
        exportTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.prepareSaveCopy(includeLocation: includeLocation)
            self.exportTask = nil
            self.isPreparingExport = false
        }
    }

    private func prepareSaveCopy(includeLocation: Bool) async {
        let capturedRoute = route
        let capturedBoardID = boardID
        let capturedEpoch = presentationEpoch
        guard await flushAndPrepareToLeaveSuccessfully(),
            !isDirty,
            route == capturedRoute,
            boardID == capturedBoardID
        else {
            if !isClosed, !isPresentationSuspended, presentationEpoch == capturedEpoch {
                error = String(
                    localized: "Não foi possível preparar o mural para exportação.", comment: "Erro ao exportar uma cópia do mural")
            }
            return
        }
        guard !isClosed, !isPresentationSuspended, presentationEpoch == capturedEpoch else { return }
        let capturedGeneration = generation
        do {
            // Cópia privada: sem dados do Mac de origem nem as prévias dos sites (a cópia do iCloud Drive e o backup não passam por aqui).
            let packageURL = try await registry.library.exportPackage(
                route, profile: .share(includeLocation: includeLocation))
            guard !isClosed, !isPresentationSuspended, presentationEpoch == capturedEpoch else {
                try? await cleanupTransferOperation(packageURL)
                return
            }
            guard boardID == capturedBoardID, generation == capturedGeneration else {
                try? await cleanupTransferOperation(packageURL)
                error = String(
                    localized: "A exportação foi cancelada porque o mural mudou.",
                    comment: "Erro ao exportar uma cópia: o mural mudou durante o preparo")
                return
            }
            exportTransfer = MuralExportTransfer(
                operationID: UUID(),
                route: route,
                boardID: capturedBoardID,
                generation: capturedGeneration,
                packageURL: packageURL)
            exportDocument = MuralPackageDocument(stagingURL: packageURL)
            isExporterPresented = true
        } catch let exportError {
            self.error =
                ErrorMessage.specificMessage(for: exportError).map {
                    String(
                        localized: "Não foi possível preparar a cópia do mural: \($0)",
                        comment: "Erro ao preparar uma cópia do mural: o valor é o motivo, uma frase completa")
                }
                ?? String(
                    localized: "Não foi possível preparar a cópia do mural.",
                    comment: "Erro ao preparar uma cópia do mural, sem motivo conhecido")
        }
    }

    func finishSaveCopy(
        _ result: Result<URL, any Error>?,
        operationID callbackOperationID: UUID
    ) async {
        let transfer = exportTransfer
        guard let transfer else { return }
        guard callbackOperationID == transfer.operationID, !isFinishingExport else { return }
        if let result {
            pendingSaveCopyResult = result
        }
        isFinishingExport = true
        isExporterPresented = false
        defer { isFinishingExport = false }
        do {
            try await cleanupTransferOperation(transfer.packageURL)
        } catch let cleanupError {
            self.error =
                ErrorMessage.specificMessage(for: cleanupError).map {
                    String(
                        localized: "Não foi possível apagar os arquivos temporários da cópia: \($0)",
                        comment: "Erro ao limpar os arquivos temporários de uma cópia do mural: o valor é o motivo, uma frase completa")
                }
                ?? String(
                    localized: "Não foi possível apagar os arquivos temporários da cópia.",
                    comment: "Erro ao limpar os arquivos temporários de uma cópia do mural, sem motivo conhecido")
            return
        }
        let completedResult = pendingSaveCopyResult
        pendingSaveCopyResult = nil
        exportTransfer = nil
        exportDocument = nil
        error = nil
        if case .some(.failure) = completedResult {
            error = String(localized: "Não foi possível salvar a cópia do mural.", comment: "Erro ao salvar uma cópia do mural")
        } else if completedResult != nil {
            notice = SessionNotice(
                title: String(localized: "Cópia salva", comment: "Título do aviso de que a cópia do mural foi salva"),
                message: String(localized: "A cópia do mural foi salva.", comment: "Mensagem do aviso de que a cópia do mural foi salva"))
        }
    }

    func retrySaveCopyCleanup() async {
        guard let operationID = exportTransfer?.operationID else { return }
        await finishSaveCopy(nil, operationID: operationID)
    }

    @discardableResult
    func promoteDraft(named requestedName: String) async -> BoardRoute? {
        // Um segundo ⌘S (ou a tecla repetindo) chega com o primeiro esperando o disco: promover de novo faria outro mural igual,
        // ou daria erro falso depois de o primeiro apagar o rascunho. Com a janela fechada, o rascunho já virou mural.
        guard case .welcomeDraft = route, !isClosed, !isPromoting else { return nil }
        isPromoting = true
        defer { isPromoting = false }
        // O aviso que já estava na tela volta se a promoção falhar: os de edição recusada durante ela esconderiam o erro.
        let errorBeforePromotion = model?.lastError
        // A nota ou o post-it aberto fecha antes da gravação: aberto, o que se escrevesse depois dela ficaria só no rascunho da
        // janela, que some quando ela fecha. Se não der para gravar, o rascunho fica na janela e o aviso diz o motivo.
        guard finishEditing() else { return nil }
        // O nome vem do rascunho, sem campo para corrigir: o que o macOS não aceita num nome de arquivo vira traço.
        let name = BoardName.sanitized(Self.normalizedName(requestedName))
        // A janela fecha logo depois da promoção (`markClosed`), sem outra gravação de saída: o histórico de desfazer acaba antes da
        // última gravação, para os arquivos dos cartões apagados saírem do rascunho em vez de seguirem para o mural salvo. Se a
        // promoção falhar, perde-se só o desfazer. As legendas em rascunho entram antes, para não registrar entrada depois do fim.
        commitCaptionDrafts()
        commitPageDrafts()
        endUndoHistory()
        guard await flushAndPrepareToLeaveSuccessfully() else { return nil }
        // O mural salvo é cópia do que acabou de ser gravado: uma edição feita durante a cópia dos `Items` (segundos com vídeo ou
        // PDF) não entraria nele e sumiria com a janela. O modelo a recusa até a promoção acabar; antes da gravação ele não
        // pode recusar, porque ela ainda publica as notas e a forma em edição, e o que muda durante ela entra na gravação.
        isCopyingDraft = true
        model?.isReadOnly = isViewOnly
        deactivateInkIfDrawingUnavailable()
        do {
            let promoted = try await registry.promoteWelcomeDraft(name: name)
            // O registry já aposentou a sessão do rascunho; esta janela não grava mais,
            // senão um autosave atrasado recriaria o package do rascunho.
            ownsRegistryReference = false
            markClosed()
            // A música continua tocando: a fonte passa a apontar para o mural salvo.
            musicPlayback.moveSource(from: boardID, to: promoted, title: name)
            notice = SessionNotice(
                title: String(localized: "Mural salvo", comment: "Título do aviso de que o rascunho virou um mural salvo"),
                message: String(
                    localized: "O rascunho agora é um mural salvo.", comment: "Mensagem do aviso de que o rascunho virou um mural salvo"))
            return promoted
        } catch let promotionError {
            isCopyingDraft = false
            model?.isReadOnly = isViewOnly
            model?.lastError = errorBeforePromotion
            self.error =
                ErrorMessage.specificMessage(for: promotionError).map {
                    String(
                        localized: "Não foi possível salvar o rascunho: \($0)",
                        comment: "Erro ao transformar o rascunho em mural salvo: o valor é o motivo, uma frase completa")
                }
                ?? String(
                    localized: "Não foi possível salvar o rascunho.",
                    comment: "Erro ao transformar o rascunho em mural salvo, sem motivo conhecido")
            return nil
        }
    }

    /// Renomeia pela própria sessão de domínio, na mesma fila dos autosaves: não há
    /// sessão antiga que possa regravar o nome anterior.
    func rename(to requestedName: String) async {
        let name = Self.normalizedName(requestedName)
        // A folha já bloqueia o nome; esta trava cobre quem chamar por outro caminho. O nome que chega do iCloud não passa aqui.
        if let issue = BoardName.issue(in: name) {
            error = String(
                localized: "Não foi possível renomear o mural: \(issue.message)",
                comment: "Erro ao renomear o mural: o valor é o motivo, uma frase completa (nome vazio, longo demais, etc.)")
            return
        }
        guard !isClosed, let domainSession else { return }
        let previous = sessionPipeline
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            do {
                try await domainSession.rename(to: name)
                let wasDirty = await domainSession.isDirty
                let persisted = try await domainSession.flush()
                self.manifestName = name
                self.adoptPersisted(persisted.manifest)
                self.musicPlayback.renameSource(boardID: self.boardID, to: name)
                // O nome também é do iCloud: esta gravação é local e avisa como qualquer outra.
                if wasDirty {
                    self.lastPersistedBoard = persisted.board
                    self.onPersisted?(persisted.board, false)
                }
            } catch let renameError {
                self.error =
                    ErrorMessage.specificMessage(for: renameError).map {
                        String(
                            localized: "Não foi possível renomear o mural: \($0)",
                            comment: "Erro ao renomear o mural: o valor é o motivo, uma frase completa")
                    } ?? String(localized: "Não foi possível renomear o mural.", comment: "Erro ao renomear o mural, sem motivo conhecido")
            }
            self.isDirty = await domainSession.isDirty
        }
        sessionPipeline = task
        await task.value
    }

    #if DEBUG
    /// Troca o `cloud` do manifesto pela própria sessão de domínio, na mesma fila dos autosaves e das junções, e grava. Gravar o
    /// manifesto pela biblioteca com a janela aberta não vale: a próxima gravação da sessão devolveria o `cloud` antigo ao disco.
    /// Liga ou desliga o modo só leitura do modelo conforme a permissão nova, sem tirá-lo enquanto o mural espera o iCloud
    /// (`isAwaitingCloud`).
    ///
    /// Se a gravação falhar, lança e o `cloud` novo continua na sessão de domínio, suja: quem chama desfaz com `setCloud` de volta.
    /// - Throws: `BoardSyncApplyError.unavailable` sem mural carregado, ou o erro da gravação.
    func setCloud(_ cloud: BoardCloudInfo?) async throws {
        guard !isClosed, let domainSession, let model else { throw BoardSyncApplyError.unavailable }
        let previous = sessionPipeline
        let work = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { throw BoardSyncApplyError.unavailable }
            do {
                try await domainSession.setCloud(cloud)
                let wasDirty = await domainSession.isDirty
                let persisted = try await domainSession.flush()
                self.cloud = cloud
                model.isReadOnly = self.isViewOnly
                self.deactivateInkIfDrawingUnavailable()
                // Gravação local como qualquer outra: avisa quem envia ao iCloud.
                if wasDirty {
                    self.lastPersistedBoard = persisted.board
                    self.onPersisted?(persisted.board, false)
                }
            } catch {
                self.isDirty = await domainSession.isDirty
                throw error
            }
            self.isDirty = await domainSession.isDirty
        }
        // A fila segue depois desta troca, tenha ela dado certo ou não.
        sessionPipeline = Task { _ = await work.result }
        try await work.value
    }
    #endif

    private static func normalizedName(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? BoardName.untitled : trimmed
    }

    #if DEBUG
    // MARK: Receber do iCloud

    /// Junta o que chegou do iCloud ao mural desta janela e só volta com o resultado no disco (regra 2). Se a gravação falhar, lança:
    /// quem chama mantém o estado antigo e marca o mural para uma busca completa da zona.
    ///
    /// Entra na mesma fila dos autosaves (`sessionPipeline`), então nunca corre junto com uma gravação. Os arquivos de
    /// `received.files` NÃO são copiados aqui: quem chama os põe em `Items/` antes, senão o cartão que chegou apareceria sem a mídia.
    /// - Throws: `BoardSyncApplyError`.
    func applyRemote(_ received: ReceivedChanges) async throws {
        guard domainSession != nil, model != nil, !isClosed else { throw BoardSyncApplyError.unavailable }
        let previous = sessionPipeline
        let work = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { throw BoardSyncApplyError.unavailable }
            try await self.mergeAndPersist(received)
        }
        // A fila segue depois desta junção, tenha ela dado certo ou não.
        sessionPipeline = Task { _ = await work.result }
        try await work.value
    }

    /// O corpo de `applyRemote`, já dentro da fila. Grava aqui mesmo, sem pedir outra volta à fila: esta tarefa a ocupa, e esperar
    /// por ela de dentro dela travaria.
    private func mergeAndPersist(_ received: ReceivedChanges) async throws {
        guard let domainSession, let model, !isClosed else { throw BoardSyncApplyError.unavailable }

        // O nome vai primeiro porque espera o domínio, e entre ler o mural e trocá-lo não pode haver espera: uma edição feita nesse
        // intervalo seria desfeita pela troca. A gravação abaixo leva nome e mural juntos.
        let name = Self.normalizedName(received.mergedName(local: manifestName))
        if name != manifestName {
            do {
                try await domainSession.rename(to: name)
            } catch {
                throw BoardSyncApplyError.saveFailed(ErrorMessage.specificMessage(for: error))
            }
            manifestName = name
        }

        // Chegou outra versão do cartão que se edita: o que está sob o cursor vale como edição feita, e a junção guarda os dois lados.
        // Se o que chegou é de outros cartões, a digitação segue sem ser mexida.
        let arriving = Set(received.changes.savedItems.map(\.id)).union(received.changes.deletedItemIDs)
        if [cellDraft?.itemID, plotDraft?.itemID].contains(where: { $0.map(arriving.contains) == true }) { commitPageDrafts() }
        let before = model.board
        // Edição local que o disco ainda não tem: a gravação traz junto o que há para enviar, e `onPersisted` não diz "só junção".
        let hadLocalEdits = lastPersistedBoard.map { $0 != before } ?? true
        var merged = BoardMerge.apply(received.changes, to: before, base: received.previousBase).board
        let previousNotes = noteDrafts
        let previousCaptions = captionDrafts
        let previousCopyIDs = draftNeedingCopyItemIDs
        reconcileDrafts(before: before, merged: &merged)
        guard model.applyMergedBoard(merged) else {
            noteDrafts = previousNotes
            captionDrafts = previousCaptions
            draftNeedingCopyItemIDs = previousCopyIDs
            // Gravação suspensa (diagrama que não foi lido): a recusa não passa sozinha, e o coordenador não refaz a busca à toa.
            if model.isPersistenceSuspended { throw BoardSyncHostError.persistenceSuspended }
            if let lastError = model.lastError {
                throw BoardSyncApplyError.saveFailed(lastError)
            }
            throw BoardSyncApplyError.boardCouldNotBeReplaced
        }

        let remainingIDs = Set(merged.items.map(\.id))
        for removedID in Set(before.items.map(\.id)).subtracting(remainingIDs) { forgetSessionState(of: removedID) }
        musicPlayback.stopIfMissing(in: model, boardID: boardID)
        AudioPlaybackController.shared.stopIfMissing(in: model)
        canonicalizeWorkspaceAfterContentMutation()
        captureBoardIfNeeded()

        pendingAutosaveDebounce?.cancel()
        pendingAutosaveDebounce = nil
        autosaveFailed = false
        if let failure = await write(takePendingWrite(), on: domainSession, fromRemote: !hadLocalEdits) {
            throw BoardSyncApplyError.saveFailed(ErrorMessage.specificMessage(for: failure))
        }
        let stillDirty = await domainSession.isDirty
        if autosaveFailed || stillDirty {
            throw BoardSyncApplyError.pendingChangesRemain
        }
    }

    /// Mesmo tipo, pasta e lugar: uma cópia que se esconderia atrás da outra.
    private static func isSameSpot(_ lhs: BoardItem, _ rhs: BoardItem) -> Bool {
        lhs.kind == rhs.kind && lhs.parentID == rhs.parentID && lhs.position == rhs.position
            && lhs.folderPosition == rhs.folderPosition
    }

    /// Mesmo conteúdo compartilhado, sem contar o id e a data de criação, que cada cópia ganha nova.
    private static func isSameCopy(_ lhs: BoardItem, _ rhs: BoardItem) -> Bool {
        var lhs = SharedFieldPolicy.shared(lhs)
        lhs.id = rhs.id
        lhs.createdAt = rhs.createdAt
        return lhs == SharedFieldPolicy.shared(rhs)
    }

    /// Regra 4: o que a pessoa está digitando não se perde nem apaga o que chegou. `before` é o mural de antes da junção e `merged`,
    /// o resultado dela, que ganha as cópias de conflito.
    ///
    /// - Texto da nota ou legenda com rascunho aberto que mudou na junção: o rascunho é juntado por linha (`TextMerge`, o texto de
    ///   antes como base). Se colide, o rascunho fica onde a pessoa digita e a versão que chegou entra como cópia de conflito, ao
    ///   lado: o contrário da regra comum, para não tirar o texto de baixo do cursor. O título e a cor que a pessoa não mexeu
    ///   acompanham o que chegou, para concluir a edição não os desfazer.
    /// - Cartão com rascunho que a junção apagou: nasce uma cópia de conflito do cartão de antes com o texto do rascunho, e o rascunho
    ///   sai (o editor fecha como em qualquer cartão apagado). Rascunho igual ao cartão de antes não tem o que proteger: sem cópia.
    private func reconcileDrafts(before: Board, merged: inout Board) {
        let now = Date.now
        var copies: [BoardItem] = []
        for id in Set(noteDrafts.keys).union(captionDrafts.keys).sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let original = before.item(id: id) else { continue }
            guard let joined = merged.item(id: id) else {
                // Contra o início da edição, não o cartão de antes: a pausa na digitação pode já ter gravado (e enviado) o rascunho.
                let typedNote = noteDrafts[id].map { $0 != (noteDraftOrigins[id] ?? NoteDraft(item: original)) } ?? false
                let typedCaption =
                    captionDrafts[id].map {
                        $0.trimmingCharacters(in: .whitespacesAndNewlines) != (original.caption ?? "")
                    } ?? false
                if typedNote || typedCaption {
                    let typed = Self.card(original, with: noteDrafts[id], caption: captionDrafts[id])
                    var copy = BoardMerge.conflictCopy(of: typed, now: now)
                    // A junção já copia o cartão apagado quando a versão daqui (a pausa gravou o rascunho) ainda não tinha ido ao
                    // iCloud: com o mesmo conteúdo, uma segunda cópia ficaria escondida em cima da primeira.
                    if !merged.items.contains(where: { Self.isSameCopy($0, copy) }) {
                        // Se a junção copiou uma versão diferente (a da pausa), a nossa sai deslocada, como uma cópia da cópia, e
                        // não por cima dela.
                        if merged.items.contains(where: { Self.isSameSpot($0, copy) }) {
                            let title = copy.title
                            copy = BoardMerge.conflictCopy(of: copy, now: now)
                            copy.title = title
                        }
                        copies.append(copy)
                    }
                }
                noteDrafts[id] = nil
                draftNeedingCopyItemIDs.remove(id)
                captionDrafts[id] = nil
                continue
            }

            var collided = false
            if var draft = noteDrafts[id] {
                if (original.text ?? "") != (joined.text ?? "") {
                    if let text = TextMerge.merge(base: original.text ?? "", local: draft.text, remote: joined.text ?? "") {
                        draft.text = text
                    } else {
                        collided = true
                    }
                }
                switch joined.kind {
                case .text:
                    if draft.title == original.title { draft.title = joined.title }
                case .sticky:
                    if draft.color == (original.stickyColor ?? .yellow) { draft.color = joined.stickyColor ?? .yellow }
                default:
                    break
                }
                noteDrafts[id] = draft
            }
            if let draft = captionDrafts[id], (original.caption ?? "") != (joined.caption ?? "") {
                if let text = TextMerge.merge(base: original.caption ?? "", local: draft, remote: joined.caption ?? "") {
                    captionDrafts[id] = text
                } else {
                    collided = true
                }
            }
            if collided { copies.append(BoardMerge.conflictCopy(of: joined, now: now)) }
        }

        guard !copies.isEmpty else { return }
        merged.items += copies
        // A cópia de um cartão que estava numa pasta apagada vai para o mural, como as cópias da própria junção.
        merged.repairStructure()
        merged.formatVersion = merged.requiredFormatVersion
    }

    /// O cartão como a conclusão da edição o deixaria com os rascunhos (as mesmas regras de `updateNote`, `updateSticky` e
    /// `setCaption`), para a cópia de um cartão apagado levar o que a pessoa digitou.
    private static func card(_ item: BoardItem, with note: NoteDraft?, caption: String?) -> BoardItem {
        var typed = item
        if let note {
            let body = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch item.kind {
            case .text:
                typed.text = body.isEmpty ? nil : note.text
                let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
                typed.title = title.isEmpty ? (typed.text.map { ContentClassifier.title(forText: $0) } ?? "") : title
                typed.titleSetByUser = ContentClassifier.shouldMarkExplicitNoteTitle(cleanTitle: title, body: typed.text)
            case .sticky:
                typed.text = body.isEmpty ? nil : body
                typed.title = typed.text.map { ContentClassifier.title(forText: $0) } ?? ""
                typed.stickyColor = note.color
            default:
                break
            }
        }
        if let caption {
            let clean = caption.trimmingCharacters(in: .whitespacesAndNewlines)
            typed.caption = clean.isEmpty ? nil : clean
        }
        return typed
    }
    #endif

    // MARK: Posições de leitura e drafts

    func readingPosition(for itemID: UUID) -> ReadingPosition? {
        readingPositions[itemID]
    }

    func readingPresentationToken(for itemID: UUID) -> ReadingPresentationToken {
        ReadingPresentationToken(
            boardID: boardID,
            generation: presentationGeneration,
            navigationGeneration: navigationGeneration,
            itemID: itemID)
    }

    func acceptsReadingPresentation(_ token: ReadingPresentationToken) -> Bool {
        token.boardID == boardID && token.generation == presentationGeneration
            && token.navigationGeneration == navigationGeneration
    }

    func registerReadingFinalizer(
        for token: ReadingPresentationToken,
        _ finalizer: @escaping ReadingPresentationFinalizer
    ) {
        guard acceptsReadingPresentation(token) else { return }
        readingFinalizers[token] = finalizer
    }

    func unregisterReadingFinalizer(for token: ReadingPresentationToken) {
        readingFinalizers.removeValue(forKey: token)
    }

    @discardableResult
    func beginReadingRestore(token: ReadingPresentationToken) -> ReadingPosition? {
        guard acceptsReadingPresentation(token) else { return nil }
        restoringReadingItems[token.itemID] = token
        return readingPositions[token.itemID]
    }

    @discardableResult
    func finishReadingRestore(token: ReadingPresentationToken) -> Bool {
        guard acceptsReadingPresentation(token), restoringReadingItems[token.itemID] == token else {
            return false
        }
        restoringReadingItems.removeValue(forKey: token.itemID)
        return true
    }

    func recordReadingPosition(_ position: ReadingPosition, token: ReadingPresentationToken) {
        guard acceptsReadingPresentation(token), token.itemID == position.targetItemID,
            restoringReadingItems[token.itemID] != token
        else { return }
        recordReadingPosition(
            position,
            boardID: token.boardID,
            generation: token.generation,
            navigationGeneration: token.navigationGeneration)
    }

    /// Marca a barreira local da tela que está restaurando uma posição. O
    /// callback inicial do ScrollView/PDFView é ignorado até `finish...`.
    @discardableResult
    func beginReadingRestore(
        for itemID: UUID,
        boardID callbackBoardID: BoardID? = nil,
        generation callbackGeneration: UInt64? = nil,
        navigationGeneration callbackNavigationGeneration: UInt64? = nil
    ) -> ReadingPosition? {
        let token = ReadingPresentationToken(
            boardID: callbackBoardID ?? boardID,
            generation: callbackGeneration ?? presentationGeneration,
            navigationGeneration: callbackNavigationGeneration ?? navigationGeneration,
            itemID: itemID)
        return beginReadingRestore(token: token)
    }

    func finishReadingRestore(for itemID: UUID) {
        restoringReadingItems.removeValue(forKey: itemID)
    }

    func recordReadingPosition(
        _ position: ReadingPosition,
        boardID callbackBoardID: BoardID,
        generation callbackGeneration: UInt64,
        navigationGeneration callbackNavigationGeneration: UInt64? = nil
    ) {
        guard acceptsPersistence(for: callbackBoardID, generation: callbackGeneration),
            callbackNavigationGeneration.map({ $0 == navigationGeneration }) ?? true,
            restoringReadingItems[position.targetItemID] == nil
        else { return }
        updateWorkspace { workspace in
            workspace.readingPositions[position.targetItemID] = position
        }
        readingPositions[position.targetItemID] = workspace.readingPositions[position.targetItemID]
    }

    // MARK: Parágrafos dobráveis

    func recordStretches(_ memory: OpenStretchMemory?, for itemID: UUID) {
        updateWorkspace { $0.openStretches[itemID] = memory }
    }

    /// Marcar uma tarefa ou redimensionar uma imagem preserva os índices dos parágrafos.
    func carryOpenStretches(of itemID: UUID, from old: String, to new: String) {
        guard var memory = workspace.openStretches[itemID], memory.matches(old) else { return }
        memory.sourceHash = KeySentenceRecord.hash(of: new)
        recordStretches(memory, for: itemID)
    }

    func captionDraft(for itemID: UUID) -> String {
        captionDrafts[itemID] ?? model?.item(id: itemID)?.caption ?? ""
    }

    func setCaptionDraft(_ text: String, for itemID: UUID) {
        // Como `setNoteDraft`: a legenda já foi publicada no começo da promoção, e a nova ficaria só nesta janela.
        guard !isPromoting else { return refuseEditDuringPromotion() }
        captionDrafts[itemID] = text
    }

    /// O aviso de quem tenta escrever enquanto o rascunho vira mural salvo.
    private func refuseEditDuringPromotion() {
        model?.lastError = String(
            localized: "O rascunho está sendo salvo. Aguarde terminar para editar.",
            comment: "Aviso ao tentar escrever enquanto o rascunho vira mural salvo")
    }

    /// Publica drafts no BoardModel antes de capturar o snapshot. A operação é
    /// síncrona no MainActor; a gravação de disco continua pertencendo ao
    /// `BoardSession` assíncrono. Cada legenda publicada é uma entrada do desfazer ("Editar Legenda"), como `setCaption`.
    func commitCaptionDrafts() {
        guard let model else { return }
        for (itemID, text) in captionDrafts {
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalized = clean.isEmpty ? nil : clean
            guard model.item(id: itemID) != nil,
                model.item(id: itemID)?.caption != normalized
            else { continue }
            recordUndo("Editar Legenda", items: [itemID]) { model.setCaption(text, for: itemID) }
        }
    }

    /// Apaga o cartão (uma pasta leva o que há nela), com desfazer: o cartão volta com o mesmo id e o arquivo dele, que fica no
    /// disco enquanto der para desfazer.
    func delete(_ itemID: UUID) {
        guard let model, !isClosed, model.item(id: itemID) != nil else { return }
        let departing = departureSnapshots(of: [itemID])
        recordUndo(deleteActionName(for: itemID), items: [itemID], includingContents: true) {
            removeItem(itemID)
        }
        playDeparture(of: departing)
    }

    /// O nome de apagar um cartão no menu Editar.
    private func deleteActionName(for itemID: UUID) -> LocalizedStringResource {
        if model?.item(id: itemID)?.kind == .folder { return "Apagar Pasta" }
        return "Apagar Cartão"
    }

    /// Apaga sem passar pelo desfazer: o cartão novo que ficou vazio some como se não tivesse sido criado.
    private func removeItem(_ itemID: UUID) {
        guard let model, !isClosed, model.item(id: itemID) != nil else { return }
        model.delete(itemID)
        guard model.item(id: itemID) == nil else { return }
        musicPlayback.stopIfMissing(in: model, boardID: boardID)
        AudioPlaybackController.shared.stopIfMissing(in: model)
        canonicalizeWorkspaceAfterContentMutation()
        forgetSessionState(of: itemID)
        captureBoardIfNeeded()
    }

    /// Esquece o que a janela guardava de um cartão que saiu do mural: rascunhos, seleção, edição e restauração de leitura.
    private func forgetSessionState(of itemID: UUID) {
        captionDrafts.removeValue(forKey: itemID)
        noteDrafts.removeValue(forKey: itemID)
        draftNeedingCopyItemIDs.remove(itemID)
        newItemIDs.remove(itemID)
        selectedItemIDs.remove(itemID)
        if editingItemID == itemID {
            editingItemID = nil
            editingHeldFiles = []
            refreshHeldFiles()
            noteDraftSave?.cancel()
            noteDraftSave = nil
        }
        restoringReadingItems.removeValue(forKey: itemID)
        moments.forget(itemID)
    }

    // MARK: Organizar

    /// Organizar Mural vale no mural, com nada aberto por cima e ao menos dois cartões soltos.
    var canTileBoard: Bool {
        acceptsNewContent && path.isEmpty && (model?.rootItems.count ?? 0) >= 2
    }

    /// Arruma os cartões soltos em mosaico BSP no formato `aspect` (largura ÷ altura da janela).
    /// - Returns: o caminho de volta para desfazer; `nil` se nenhum cartão mudou de lugar.
    @discardableResult
    func tileBoard(aspect: Double) -> BoardArrangement? {
        guard restoration.acceptsPersistence, !isClosed, path.isEmpty, let model else { return nil }
        let positions = BoardTiling.bsp(model.rootItems, aspect: aspect)
        let previous = model.arrange(positions)
        guard !previous.isEmpty else { return nil }
        captureBoardIfNeeded()
        return BoardArrangement(previous: previous, arranged: positions.filter { previous[$0.key] != nil })
    }

    /// Devolve a `previous` só os cartões que continuam onde a organização os pôs: um cartão movido
    /// depois fica onde a pessoa o deixou.
    /// - Returns: o caminho inverso (refazer); `nil` se nenhum cartão pôde voltar.
    @discardableResult
    func revert(_ arrangement: BoardArrangement) -> BoardArrangement? {
        guard restoration.acceptsPersistence, !isClosed, let model else { return nil }
        let restorable = arrangement.previous.filter { itemID, _ in
            guard let item = model.item(id: itemID), item.parentID == nil else { return false }
            return item.position == arrangement.arranged[itemID]
        }
        guard !restorable.isEmpty else { return nil }
        model.arrange(restorable)
        captureBoardIfNeeded()
        return BoardArrangement(
            previous: restorable, arranged: arrangement.arranged.filter { restorable[$0.key] != nil }
        ).reversed
    }

    /// Põe a organização na pilha de desfazer da janela; desfazer registra o refazer, e assim por diante.
    func registerUndo(of arrangement: BoardArrangement, in undoManager: UndoManager, animation: Animation?) {
        guard !isClosed, !windowCloseHandled else { return }
        undoManager.registerUndo(withTarget: self) { [self, weak undoManager] _ in
            guard !isClosed else { return }
            revealForUndo?()
            var reverse: BoardArrangement?
            withAnimation(animation) { reverse = revert(arrangement) }
            guard let reverse, let undoManager else { return }
            registerUndo(of: reverse, in: undoManager, animation: animation)
        }
        undoManager.setActionName(String(localized: "Organizar Mural", comment: "Nome da ação no menu Editar (Desfazer Organizar Mural)"))
    }

    // MARK: Desfazer

    /// Quantas ações o desfazer da janela guarda. Sem limite, um mural aberto o dia inteiro seguraria os arquivos de tudo que
    /// foi apagado até a aba fechar.
    static let undoLevels = 50

    /// O desfazer da janela, entregue pelo `RootView` quando o mural aparece. É um por janela, compartilhado por todas as abas;
    /// cada entrada age na sessão que a registrou (o alvo), mesmo com outra aba na frente.
    @ObservationIgnored weak var undoManager: UndoManager? {
        didSet {
            guard let undoManager, undoManager.levelsOfUndo == 0 || undoManager.levelsOfUndo > Self.undoLevels else { return }
            undoManager.levelsOfUndo = Self.undoLevels
        }
    }

    /// A animação de desfazer e refazer; o `RootView` a desliga com Reduzir Movimento.
    @ObservationIgnored var undoAnimation: Animation?

    /// Traz a aba desta sessão para a frente antes de desfazer nela; quem liga é o `RootView`, que conhece as abas.
    @ObservationIgnored var revealForUndo: (@MainActor () -> Void)?

    /// Faz `change` e, se ele mudou os cartões, textos, traços ou ligações citados, põe a mudança na pilha de desfazer da janela
    /// com o nome que o menu Editar mostra ("Desfazer Mover"). Uma pasta citada com `includingContents` leva junto o que há nela.
    /// As ligações dos cartões citados entram sozinhas no retrato: apagar um cartão e desfazer devolve o cartão e as ligações dele.
    @discardableResult
    func recordUndo<Result>(
        _ name: LocalizedStringResource, items: Set<UUID> = [], freeTexts: Set<UUID> = [], strokes: Set<UUID> = [],
        connectors: Set<UUID> = [], includingContents: Bool = false, _ change: () -> Result
    ) -> Result {
        recordUndo(
            String(localized: name), items: items, freeTexts: freeTexts, strokes: strokes, connectors: connectors,
            includingContents: includingContents, change)
    }

    /// A mesma entrada com o nome já em texto (de uma fonte que não é literal). O literal prefere a versão traduzível acima.
    @_disfavoredOverload
    @discardableResult
    func recordUndo<Result>(
        _ name: String, items: Set<UUID> = [], freeTexts: Set<UUID> = [], strokes: Set<UUID> = [],
        connectors: Set<UUID> = [], includingContents: Bool = false, _ change: () -> Result
    ) -> Result {
        guard let model, undoManager != nil else { return change() }
        let before = model.snapshot(
            itemIDs: items, freeTextIDs: freeTexts, strokeIDs: strokes, connectorIDs: connectors,
            includingContents: includingContents)
        let result = change()
        if let edit = model.edit(since: before) { registerUndo(edit, named: name) }
        return result
    }

    /// Põe na pilha de desfazer a criação destes cartões, textos, traços ou ligações, que já estão no mural: desfazer os apaga,
    /// refazer os devolve. `reveals: false` quando quem chama já levou (ou vai levar) o mural até o cartão novo.
    func recordCreation(
        _ name: LocalizedStringResource, items: Set<UUID> = [], freeTexts: Set<UUID> = [], strokes: Set<UUID> = [],
        connectors: Set<UUID> = [], reveals: Bool = true
    ) {
        recordCreation(
            String(localized: name), items: items, freeTexts: freeTexts, strokes: strokes, connectors: connectors, reveals: reveals)
    }

    /// A mesma entrada com o nome já em texto (de uma fonte que não é literal). O literal prefere a versão traduzível acima.
    @_disfavoredOverload
    func recordCreation(
        _ name: String, items: Set<UUID> = [], freeTexts: Set<UUID> = [], strokes: Set<UUID> = [], connectors: Set<UUID> = [],
        reveals: Bool = true
    ) {
        guard let model, undoManager != nil, !items.isEmpty || !freeTexts.isEmpty || !strokes.isEmpty || !connectors.isEmpty,
            let edit = model.edit(
                since: .absent(itemIDs: items, freeTextIDs: freeTexts, strokeIDs: strokes, connectorIDs: connectors))
        else { return }
        registerUndo(edit, named: name)
        // Só os soltos no mural têm onde tocar: o que nasceu dentro de uma pasta não aparece no canvas.
        moments.start(.arrival, for: items.filter { model.item(id: $0)?.parentID == nil })
        if reveals { revealNewCard(items: items, freeTexts: freeTexts) }
    }

    /// Cartões ou textos novos, soltos na raiz com o mural na frente, que nasceram fora da área útil (a âncora não existia, ou não
    /// havia vaga nela): o mural desliza até eles. Um lote vale pela caixa que cobre todos, para nenhum sumir debaixo da barra. A
    /// rolagem do canvas nunca anima, então vale igual com Reduzir Movimento.
    private func revealNewCard(items: Set<UUID>, freeTexts: Set<UUID>) {
        guard path.isEmpty, let model, let visible = visibleBoardRect else { return }
        let frames =
            items.compactMap { model.item(id: $0) }.filter { $0.parentID == nil }.map(SearchReveal.logicalFrame(of:))
            + freeTexts.compactMap { model.freeText(id: $0) }.map(SearchReveal.logicalFrame(of:))
        guard let first = frames.first else { return }
        let box = frames.dropFirst().reduce(first) { $0.union($1) }
        if let center = NewCardReveal.center(of: box, visible: visible) { zoom.scroll(toCenter: center) }
    }

    /// As entradas "Desenhar" das formas que foram para as alças, cada uma com um alvo próprio na pilha: apagar a forma (⌫)
    /// tira só a entrada dela, e o fim do histórico tira todas (`endUndoHistory`). A entrada sai daqui ao ser desfeita.
    @ObservationIgnored private var shapeCreationTokens: [UUID: ShapeCreationToken] = [:]

    /// A forma solta entra no desfazer na hora, ainda fora do mural: o menu Editar, o ⌘Z e o botão da barra a tiram como
    /// qualquer ação ("Desfazer Desenhar"), sem que nada precise interceptar o comando, e o refazer que ficava na pilha sai, como
    /// depois de qualquer ação nova. A forma em si só vai para o mural ao ser concluída (`commitShape`, sem outra entrada).
    func registerShapeCreation(_ id: UUID) {
        guard let undoManager, !isClosed, !windowCloseHandled, model != nil else { return }
        let token = ShapeCreationToken()
        shapeCreationTokens[id] = token
        // A entrada segura a sessão, como as outras; o fim do histórico a tira da pilha.
        undoManager.registerUndo(withTarget: token) { [self] _ in
            shapeCreationTokens[id] = nil
            undoShapeCreation(id)
        }
        undoManager.setActionName(String(localized: "Desenhar", comment: "Nome da ação no menu Editar (Desfazer Desenhar)"))
    }

    /// A forma ainda tem a entrada "Desenhar" na pilha (sem desfazer quando ela foi solta, não tem).
    func hasShapeCreationEntry(_ id: UUID) -> Bool {
        shapeCreationTokens[id] != nil
    }

    /// Tira da pilha a entrada "Desenhar" de uma forma que não chegou ao mural (apagada nas alças, ou recusada por um mural só
    /// para ver ou cheio): desfazer não pode oferecer uma ação que não deixou nada.
    func forgetShapeCreation(_ id: UUID) {
        guard let token = shapeCreationTokens.removeValue(forKey: id), let undoManager else { return }
        undoManager.removeAllActions(withTarget: token)
        NotificationCenter.default.post(UndoHistoryDidChangeMessage(), subject: undoManager)
    }

    /// Desfaz a entrada "Desenhar" de uma forma das alças. Ainda nas alças, ela vai antes para o mural como está agora (sem
    /// outra entrada: aqui já é o desfazer) e sai pelo caminho comum, que põe o refazer na pilha. Refazer a devolve concluída.
    private func undoShapeCreation(_ id: UUID) {
        guard !isClosed, let model else { return }
        if let stroke = ink.takePendingShape(id) { model.addStroke(stroke) }
        revealForUndo?()
        let removed = withAnimation(undoAnimation) {
            recordUndo("Desenhar", strokes: [id]) { model.removeStrokes(ids: [id]) }
        }
        if removed { captureBoardIfNeeded() }
    }

    /// Põe a alteração na pilha de desfazer. Desfazer registra o refazer com o mesmo nome, e assim por diante.
    ///
    /// A entrada segura a sessão (a closure a captura) até sair da pilha: o `UndoManager` não retém o alvo, e uma entrada de uma
    /// sessão já liberada chamaria um objeto que não existe. Ao fechar, `endUndoHistory()` tira as entradas dela da pilha.
    private func registerUndo(_ edit: BoardEdit, named name: String) {
        guard let undoManager, !isClosed, !windowCloseHandled, model != nil else { return }
        let hold = edit.changesPresence ? holdFiles(edit.fileNames) : nil
        undoManager.registerUndo(withTarget: self) { [self] _ in
            // A closure guarda a retenção: os arquivos ficam segurados enquanto esta entrada existir na pilha.
            withExtendedLifetime(hold) { applyUndo(edit, named: name) }
        }
        undoManager.setActionName(name)
    }

    /// Os arquivos de cada entrada desta sessão que ainda está na pilha de desfazer ou de refazer, pela retenção da entrada.
    @ObservationIgnored private var undoFileHolds: [ObjectIdentifier: Set<String>] = [:]
    /// Os anexos da nota atualmente em edição: permanecem protegidos no disco até `finishEditing()`, para que um `⌘Z` dentro
    /// do editor nunca restaure uma marcação cujo arquivo já foi apagado por uma exportação ou gravação intermediária.
    @ObservationIgnored private var editingHeldFiles: Set<String> = []

    /// Segura os arquivos de uma entrada nova e devolve a retenção que a entrada guarda; `nil` sem arquivos.
    private func holdFiles(_ names: Set<String>) -> UndoFileHold? {
        guard !names.isEmpty else { return nil }
        let hold = UndoFileHold { [weak self] id in self?.releaseUndoFileHold(id) }
        undoFileHolds[ObjectIdentifier(hold)] = names
        refreshHeldFiles()
        return hold
    }

    /// A entrada saiu da pilha: os arquivos que só ela segurava voltam à fila de remoção normal.
    private func releaseUndoFileHold(_ id: ObjectIdentifier) {
        guard undoFileHolds.removeValue(forKey: id) != nil else { return }
        refreshHeldFiles()
    }

    /// O modelo segura a união dos arquivos das entradas vivas e dos anexos da nota em edição.
    private func refreshHeldFiles() {
        var held = undoFileHolds.values.reduce(into: editingHeldFiles) { $0.formUnion($1) }
        if let editingItemID, let item = model?.item(id: editingItemID) {
            held.formUnion(item.assetFileNames)
        }
        model?.setHeldFiles(held)
    }

    /// Desfaz (ou refaz) a alteração no mural desta sessão e registra o caminho de volta.
    private func applyUndo(_ edit: BoardEdit, named name: String) {
        guard !isClosed, let model else { return }
        revealForUndo?()
        var inverse: BoardEdit?
        let present = Set(model.board.items.lazy.map(\.id))
        withAnimation(undoAnimation) { inverse = model.revert(edit) }
        // Os cartões que o desfazer (ou o refazer) devolveu ao mural chegam como os criados agora.
        moments.start(.arrival, for: model.board.items.lazy.filter { $0.parentID == nil && !present.contains($0.id) }.map(\.id))
        guard let inverse else {
            // Tudo que a ação mudou já mudou de novo (aqui ou no iCloud): não há caminho de volta para registrar. O mural só para
            // ver já avisou pelo próprio `revert`.
            if !model.isReadOnly, !model.isPersistenceSuspended {
                model.lastError =
                    undoManager?.isRedoing == true
                    ? String(
                        localized: "Nada para refazer em “\(name)”: o que essa ação mudou já foi alterado depois.",
                        comment: "Aviso ao refazer: o valor é o nome da ação do menu Editar")
                    : String(
                        localized: "Nada para desfazer em “\(name)”: o que essa ação mudou já foi alterado depois.",
                        comment: "Aviso ao desfazer: o valor é o nome da ação do menu Editar")
            }
            return
        }
        // O que saiu do mural sai também do que a janela guardava dele; a legenda em rascunho acompanha a que voltou.
        for id in inverse.before.itemIDs {
            if model.item(id: id) == nil {
                forgetSessionState(of: id)
            } else if captionDrafts[id] != nil {
                captionDrafts[id] = model.item(id: id)?.caption ?? ""
            }
        }
        musicPlayback.stopIfMissing(in: model, boardID: boardID)
        AudioPlaybackController.shared.stopIfMissing(in: model)
        canonicalizeWorkspaceAfterContentMutation()
        captureBoardIfNeeded()
        registerUndo(inverse, named: name)
    }

    /// Fim do histórico de desfazer desta sessão (aba fechando, rascunho salvo ou app saindo): tira da pilha da janela tudo que age
    /// nela, solta os arquivos que esperavam um desfazer e já apaga os que a versão gravada e o mural atual não citam.
    ///
    /// A limpeza não espera outra gravação: sem nada novo a gravar, os arquivos ficariam no pacote até a próxima abertura. Ela entra
    /// na mesma fila das gravações (`sessionPipeline`), depois da que estiver em andamento, para conferir com a versão que de fato
    /// ficou no disco (`lastPersistedBoard`). Sem versão gravada conhecida (a sessão abriu suja), os arquivos esperam a próxima
    /// gravação, que finaliza a fila.
    /// - Returns: a limpeza na fila, para quem precisa esperá-la (saída do app, testes); `nil` sem mural carregado.
    @discardableResult
    func endUndoHistory() -> Task<Void, Never>? {
        // A forma nas alças vai para o mural antes, para ser gravada com ele; a entrada dela sai junto com as outras logo abaixo.
        ink.commitPendingShape()
        if let undoManager {
            // O grupo automático do evento (`groupsByEvent`) ainda aberto guarda as entradas novas fora do alcance de
            // `removeAllActions(withTarget:)`: ao fechar no fim do evento, elas voltariam à pilha segurando a sessão. Fecha-o antes,
            // como o próprio `undo()` faz com o grupo de nível 1. Um grupo aninhado aberto por outro código (nível maior) não é
            // fechado aqui, para não quebrar o `endUndoGrouping` de quem o abriu.
            if undoManager.groupsByEvent, undoManager.groupingLevel == 1 {
                undoManager.endUndoGrouping()
            }
            undoManager.removeAllActions(withTarget: self)
            for token in shapeCreationTokens.values {
                undoManager.removeAllActions(withTarget: token)
            }
            NotificationCenter.default.post(UndoHistoryDidChangeMessage(), subject: undoManager)
        }
        shapeCreationTokens.removeAll()
        guard let model else { return nil }
        undoFileHolds.removeAll()
        model.releaseHeldFiles()
        let previous = sessionPipeline
        let cleanup = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, let persisted = self.lastPersistedBoard else { return }
            self.model?.finalizeDeferredDeletions(persistedBoard: persisted)
        }
        sessionPipeline = cleanup
        return cleanup
    }

    // MARK: Seleção

    /// Cartões do nível aberto, os únicos que entram na seleção; a página de um item não tem.
    var selectableItemIDs: Set<UUID> {
        guard let model else { return [] }
        switch path.last {
        case nil: return Set(model.rootItems.map(\.id))
        case .collection(let folderID)?: return Set(model.children(of: folderID).map(\.id))
        case .item?: return []
        }
    }

    /// Marcação que ainda vale: um cartão apagado ou guardado numa pasta sai sozinho.
    var currentSelection: Set<UUID> {
        guard !selectedItemIDs.isEmpty else { return [] }
        return selectedItemIDs.intersection(selectableItemIDs)
    }

    /// Seletor aberto: ⌘ segurado ou algum cartão marcado. Aberto, o clique marca em vez de abrir.
    var isSelecting: Bool {
        isCommandSelecting || isMarkingMode || !currentSelection.isEmpty
    }

    /// Liga ou desliga o modo de marcar; desligar também tira a marcação. Não vale na página de um item, que não tem seletor.
    func toggleMarkingMode() {
        guard !isClosed else { return }
        if isMarkingMode {
            clearSelection()
        } else if !isItemPage {
            isMarkingMode = true
            // Marcar e desenhar disputariam o mesmo clique: a ferramenta de desenho sai.
            ink.deactivate()
        }
    }

    private var isItemPage: Bool {
        if case .item? = path.last { return true }
        return false
    }

    func toggleSelection(_ itemID: UUID) {
        guard !isClosed, selectableItemIDs.contains(itemID) else { return }
        markingOrder.removeAll { $0 == itemID }
        if selectedItemIDs.remove(itemID) == nil {
            selectedItemIDs.insert(itemID)
            markingOrder.append(itemID)
        }
        // ⌫ prioriza a ligação marcada. Ao marcar um cartão, limpa a marcação da ligação.
        if selectedConnectorID != nil { selectedConnectorID = nil }
    }

    /// A ordem em que os cartões foram marcados pelo clique, para Ligar Marcados sair do primeiro e chegar no segundo. O retângulo
    /// de Shift + arrastar não tem ordem e não entra aqui; quem lê filtra pelo que continua marcado (`currentSelection`).
    @ObservationIgnored private(set) var markingOrder: [UUID] = []

    /// Marca todos os cartões do nível aberto (Editar › Selecionar Tudo).
    func selectAll() {
        select(selectableItemIDs)
    }

    func clearSelection() {
        isMarkingMode = false
        selectedItemIDs = []
        markingOrder = []
        selectedConnectorID = nil
    }

    /// Marca uma ligação no mural ou tira a marcação ao clicar no fundo (`nil`).
    func selectConnector(_ id: UUID?) {
        guard let id else {
            if selectedConnectorID != nil { selectedConnectorID = nil }
            return
        }
        guard !isClosed, path.isEmpty, model?.board.connector(id: id) != nil, selectedConnectorID != id else { return }
        selectedConnectorID = id
    }

    /// Marca exatamente estes cartões (o retângulo de Shift + arrastar); os que não são do nível aberto ficam de fora.
    func select(_ itemIDs: Set<UUID>) {
        guard !isClosed else { return }
        let selection = itemIDs.intersection(selectableItemIDs)
        if selection != selectedItemIDs { selectedItemIDs = selection }
        if selectedConnectorID != nil { selectedConnectorID = nil }
    }

    /// Apaga de uma vez os cartões marcados; uma pasta leva o conteúdo junto, como ao apagar um só.
    /// Desfazer devolve todos de uma vez.
    func deleteSelection() {
        let itemIDs = currentSelection
        selectedItemIDs = []
        guard let first = itemIDs.first else { return }
        let name: LocalizedStringResource
        if itemIDs.count == 1 {
            name = deleteActionName(for: first)
        } else {
            name = "Apagar Cartões"
        }
        let departing = departureSnapshots(of: itemIDs)
        recordUndo(name, items: itemIDs, includingContents: true) {
            for itemID in itemIDs {
                removeItem(itemID)
            }
        }
        playDeparture(of: departing)
    }

    func move(_ itemID: UUID, to position: BoardPoint) {
        guard !isClosed else { return }
        recordUndo("Mover", items: [itemID]) { model?.move(itemID, to: position) }
        captureBoardIfNeeded()
    }

    /// Desloca os cartões marcados do mural, com uma gravação só e pelo mesmo caminho do arrasto em grupo. Sem marcação, fora do
    /// mural ou sem permissão de edição, não faz nada.
    @discardableResult
    func nudgeSelection(by delta: CGSize) -> Bool {
        guard canEdit, path.isEmpty, let model else { return false }
        let origins = currentSelection.reduce(into: [UUID: BoardPoint]()) { result, id in
            if let position = model.item(id: id)?.position { result[id] = position }
        }
        guard !origins.isEmpty else { return false }
        // O grupo inteiro para quando o cartão mais à esquerda/acima chega ao limite, como no arrasto (senão o grupo se deforma).
        let minX = origins.values.map(\.x).min() ?? 0
        let minY = origins.values.map(\.y).min() ?? 0
        let dx = max(min(0, (BoardLayout.minimumCoordinate - minX).rounded(.up)), delta.width.rounded())
        let dy = max(min(0, (BoardLayout.minimumCoordinate - minY).rounded(.up)), delta.height.rounded())
        let positions = origins.mapValues { BoardPoint(x: $0.x + dx, y: $0.y + dy) }
        moveGroup(from: origins, to: positions)
        return true
    }

    /// Move a seleção em uma única gravação, desde que nenhum cartão tenha mudado durante o gesto.
    func moveGroup(from origins: [UUID: BoardPoint], to positions: [UUID: BoardPoint]) {
        guard canEdit, path.isEmpty, let model, !origins.isEmpty, Set(origins.keys) == Set(positions.keys),
            origins.allSatisfy({ id, position in model.item(id: id)?.parentID == nil && model.item(id: id)?.position == position })
        else { return }
        guard recordUndo("Mover", items: Set(origins.keys), { !model.arrange(positions).isEmpty }) else { return }
        captureBoardIfNeeded()
    }

    func moveGroupIntoFolder(from origins: [UUID: BoardPoint], folderID: UUID) {
        guard canEdit, path.isEmpty,
            recordUndo("Mover para a Pasta", items: Set(origins.keys), { model?.moveGroupIntoFolder(origins, folderID: folderID) == true })
        else { return }
        canonicalizeWorkspaceAfterContentMutation()
        captureBoardIfNeeded()
    }

    /// Grava o tamanho de um post-it solto no mural; `nil` devolve o tamanho padrão.
    func resize(_ itemID: UUID, to size: BoardSize?) {
        guard !isClosed, recordUndo("Mudar Tamanho", items: [itemID], { model?.resize(itemID, to: size) == true }) else { return }
        captureBoardIfNeeded()
    }

    /// Grava posição e tamanho de um cartão solto numa só alteração, quando a pessoa arrasta um canto que não é o de baixo à
    /// direita. Não leva o cartão para cima dos outros.
    func resize(_ itemID: UUID, to size: BoardSize?, at origin: BoardPoint) {
        guard !isClosed, recordUndo("Mudar Tamanho", items: [itemID], { model?.resize(itemID, to: size, at: origin) == true })
        else { return }
        captureBoardIfNeeded()
    }

    func moveIntoFolder(_ itemID: UUID, folderID: UUID) {
        guard !isClosed else { return }
        recordUndo("Mover para a Pasta", items: [itemID]) { model?.moveIntoFolder(itemID, folderID: folderID) }
        canonicalizeWorkspaceAfterContentMutation()
        captureBoardIfNeeded()
    }

    func moveToBoard(_ itemID: UUID) {
        guard !isClosed else { return }
        recordUndo("Mover para o Mural", items: [itemID]) { model?.moveToBoard(itemID) }
        canonicalizeWorkspaceAfterContentMutation()
        captureBoardIfNeeded()
    }

    /// Sobe o cartão para a pasta que contém a pasta dele (ou para o mural, se não houver).
    func moveUp(_ itemID: UUID) {
        guard !isClosed else { return }
        let parentID = model?.item(id: itemID)?.parentID
        let name: LocalizedStringResource
        if parentID.flatMap({ model?.item(id: $0)?.parentID }) == nil {
            name = "Mover para o Mural"
        } else {
            name = "Mover para a Pasta de Cima"
        }
        recordUndo(name, items: [itemID]) { model?.moveUp(itemID) }
        canonicalizeWorkspaceAfterContentMutation()
        captureBoardIfNeeded()
    }

    /// Define a cor do cartão (`nil` tira a cor) e agenda a gravação; escolher a cor que o cartão já tem não faz nada.
    func setColorTag(_ color: TagColor?, for itemID: UUID) {
        guard !isClosed else { return }
        guard recordUndo(Self.colorActionName(color), items: [itemID], { model?.setColorTag(color, for: itemID) == true }) else {
            return
        }
        captureBoardIfNeeded()
    }

    /// O nome da ação de cor no menu Editar.
    private static func colorActionName(_ color: TagColor?) -> LocalizedStringResource {
        if color == nil { return "Remover Cor" }
        return "Mudar Cor"
    }

    /// Renomeia a pasta e agenda a gravação; nome vazio ou igual ao atual não muda nada.
    func renameFolder(_ itemID: UUID, to name: String) {
        guard !isClosed, recordUndo("Renomear", items: [itemID], { model?.renameFolder(itemID, to: name) == true }) else { return }
        captureBoardIfNeeded()
    }

    /// Renomeia qualquer cartão, preservando corpo, legenda e metadados.
    func renameItem(_ itemID: UUID, to name: String) {
        guard !isClosed, recordUndo("Renomear", items: [itemID], { model?.renameItem(itemID, to: name) == true }) else { return }
        captureBoardIfNeeded()
    }

    /// Define ou remove a legenda de qualquer cartão e mantém o rascunho da página de imagem sincronizado.
    func setCaption(_ text: String, for itemID: UUID) {
        guard !isClosed, let model, model.item(id: itemID) != nil else { return }
        let previous = model.item(id: itemID)?.caption
        recordUndo("Editar Legenda", items: [itemID]) { model.setCaption(text, for: itemID) }
        let updated = model.item(id: itemID)?.caption
        captionDrafts[itemID] = updated ?? ""
        guard previous != updated else { return }
        captureBoardIfNeeded()
    }

    /// Dá a cor (ou tira, com `nil`) a todos os cartões marcados, com uma gravação só. A marcação continua,
    /// para a pessoa poder fazer mais alguma coisa com os mesmos cartões.
    func colorSelection(_ color: TagColor?) {
        guard !isClosed, let model else { return }
        let selection = currentSelection
        let changed = recordUndo(Self.colorActionName(color), items: selection) {
            var changed = false
            for itemID in selection where model.setColorTag(color, for: itemID) {
                changed = true
            }
            return changed
        }
        if changed { captureBoardIfNeeded() }
    }

    /// Uma mudança pode chegar enquanto a gravação de saída espera a fila (o iCloud, uma importação que termina) ou depois de
    /// ela conferir tudo e antes de quem esperava voltar; ao fechar, `markClosed` cancelaria a gravação agendada para ela.
    /// Por isso grava de novo enquanto houver mudança que nenhuma gravação de saída viu. O teto impede que uma sequência sem
    /// fim de mudanças prenda a saída; o que sobra deixa a janela suja, e a saída não responde "tudo gravado".
    func flushAndPrepareToLeave() async {
        for _ in 0..<4 {
            guard !isClosed else { return }
            let task = leaveFlushTask ?? startLeaveFlush()
            await task.value
            guard !autosaveFailed, mutationSequence != leaveFlushedSequence else { return }
        }
        if !isClosed { isDirty = true }
    }

    /// A tarefa se tira de `leaveFlushTask` ao acabar: quem volta da espera depois disso começa outra, em vez de esperar de
    /// novo uma que já terminou.
    private func startLeaveFlush() -> Task<Void, Never> {
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performFlushAndPrepareToLeave()
            self.leaveFlushTask = nil
        }
        leaveFlushTask = task
        return task
    }

    func flushAndPrepareToLeaveSuccessfully() async -> Bool {
        await flushAndPrepareToLeave()
        return !isDirty && noteDrafts.isEmpty
    }

    /// Flushes the session once after the real `NSWindow` close notification.
    /// A failed flush deliberately leaves the registry entry in place so a
    /// later scene can recover the dirty session.  Repeated notifications
    /// share the in-flight operation and never retire the registry twice.
    /// Depois disso a janela fica fechada: callbacks tardios não gravam mais nada.
    func handleWindowWillClose() async {
        guard route != .library else { return }
        if let windowCloseTask {
            await windowCloseTask.value
            return
        }
        guard !windowCloseHandled else { return }
        // A forma já desenhada e o que está sob o cursor precisam entrar no modelo antes que o fechamento bloqueie novas edições.
        ink.commitPendingShape()
        commitPageDrafts()
        windowCloseHandled = true
        openSessions.retainDraftsDuringClose(self)
        let photoTask = photoImportTask
        invalidatePresentation()

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.prepareToClose(awaiting: photoTask)
            self.markClosed()
            await self.releaseRegistryReference()
        }
        windowCloseTask = task
        await task.value
        windowCloseTask = nil
    }

    /// Encerra as gravações desta janela: nenhum autosave, captura ou watchdog depois.
    private func markClosed() {
        isClosed = true
        photoImportTask?.cancel()
        photoImportTask = nil
        photoImportOperationID = nil
        cancelPendingNoteImagePastes()
        exportTask?.cancel()
        exportTask = nil
        isPreparingExport = false
        // Depois de apresentar o painel, só o retorno do exportador libera a cópia que o writer ainda pode estar lendo.
        // Com o painel de salvar a imagem aberto, o PNG temporário não serve mais.
        fileExport.finish()
        openSessions.unregister(self)
        pendingAutosaveDebounce?.cancel()
        pendingAutosaveDebounce = nil
        noteDraftSave?.cancel()
        noteDraftSave = nil
        canvasCaptureDebounce?.cancel()
        canvasCaptureDebounce = nil
        restorationWatchdog?.cancel()
        restorationWatchdog = nil
    }

    /// Consolida drafts, zoom e posição e grava pela mesma fila dos autosaves. Toda
    /// chamada à sessão de domínio passa por `sessionPipeline`: um flush paralelo a um
    /// `update` faria a sessão recusar a mutação e mostrar um erro falso.
    private func performFlushAndPrepareToLeave() async {
        guard let domainSession else {
            leaveFlushedSequence = mutationSequence
            return
        }
        // A forma nas alças entra no que vai ser gravado (saída do app, cópia, envio do arquivo).
        ink.commitPendingShape()
        commitCaptionDrafts()
        commitPageDrafts()
        commitNoteDrafts()
        captureBoardIfNeeded()
        let canvas = zoom.prepareToLeave()
        recordCanvas(canvas)
        pendingAutosaveDebounce?.cancel()
        pendingAutosaveDebounce = nil
        let sequence = mutationSequence
        enqueueAutosave()
        isSaving = true
        defer { isSaving = false }
        await sessionPipeline?.value
        guard !autosaveFailed else {
            isDirty = true
            return
        }
        isDirty = await domainSession.isDirty
        leaveFlushedSequence = sequence
        // Sem nada a gravar, a fila não passou pela finalização: os arquivos soltos por `endUndoHistory()` saem aqui, conferidos
        // com a versão gravada, como depois de uma gravação.
        if !isDirty, let lastPersistedBoard {
            model?.finalizeDeferredDeletions(persistedBoard: lastPersistedBoard)
        }
    }

    /// A limpeza de uma cópia já salva falhou e espera ser repetida (o mesmo caminho de `retryFlush`).
    var hasPendingSaveCopyCleanup: Bool {
        exportTransfer != nil && !isExporterPresented && !isFinishingExport
    }

    func retryFlush() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if hasPendingSaveCopyCleanup {
                await retrySaveCopyCleanup()
            } else {
                await flushAndPrepareToLeave()
            }
        }
    }

    private func updateWorkspace(_ update: (inout BoardWorkspaceState) -> Void) {
        guard restoration.acceptsPersistence, !isClosed else { return }
        var changed = workspace
        update(&changed)
        guard changed != workspace else { return }
        mutationSequence &+= 1
        workspace = changed
        readingPositions = changed.readingPositions
        if themePalette != changed.themePalette { themePalette = changed.themePalette }
        if foldOverrides != changed.foldOverrides { foldOverrides = changed.foldOverrides }
        pendingWorkspace = changed
        pendingWorkspaceSequence = mutationSequence
        scheduleAutosave()
    }

    private func canonicalizeWorkspaceAfterContentMutation() {
        guard let model, !isClosed else { return }
        var canonical = workspace.canonicalized(for: model.board).state
        // A escolha de dobra fica mesmo com a nota apagada: desfazer devolve a nota com ela. A sobra sai na próxima carga.
        canonical.foldOverrides = workspace.foldOverrides
        guard canonical != workspace else { return }
        workspace = canonical
        readingPositions = canonical.readingPositions
        if themePalette != canonical.themePalette { themePalette = canonical.themePalette }
        path = Self.destinations(from: canonical.path, board: model.board)
        filter = Self.filter(from: canonical.filter, path: path, board: model.board)
        navigationGeneration &+= 1
        mutationSequence &+= 1
        pendingWorkspace = canonical
        pendingWorkspaceSequence = mutationSequence
        scheduleAutosave()
    }

    private func scheduleAutosave() {
        guard !isClosed else { return }
        pendingAutosaveDebounce?.cancel()
        pendingAutosaveDebounce = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled, !self.isClosed else { return }
                enqueueAutosave()
            } catch is CancellationError {
                return
            } catch {
                self?.error = ErrorMessage.message(for: error)
                self?.isDirty = true
            }
        }
    }

    /// O que a janela capturou e ainda não entregou ao domínio, com a sequência de cada parte para a falha saber se há algo mais novo.
    private struct PendingWrite {
        var board: Board?
        var workspace: BoardWorkspaceState?
        var boardSequence: UInt64?
        var workspaceSequence: UInt64?
    }

    private func takePendingWrite() -> PendingWrite {
        let pending = PendingWrite(
            board: pendingBoard, workspace: pendingWorkspace, boardSequence: pendingBoardSequence,
            workspaceSequence: pendingWorkspaceSequence)
        pendingBoard = nil
        pendingWorkspace = nil
        pendingBoardSequence = nil
        pendingWorkspaceSequence = nil
        return pending
    }

    private func enqueueAutosave() {
        guard let domainSession, !isClosed else { return }
        autosaveFailed = false
        let pending = takePendingWrite()
        let previous = sessionPipeline
        pendingWriteCount += 1
        sessionPipeline = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            defer { self.pendingWriteCount -= 1 }
            guard !Task.isCancelled else { return }
            await self.write(pending, on: domainSession, fromRemote: false)
        }
    }

    /// Adota a data de atualização que a gravação decidiu (Informações) e avisa quem mostra a lista quando ela mudou.
    private func adoptPersisted(_ manifest: BoardManifest) {
        guard manifestUpdatedAt != manifest.updatedAt else { return }
        manifestUpdatedAt = manifest.updatedAt
        onManifestUpdated?()
    }

    /// Entrega o capturado ao domínio e grava. É o corpo de um autosave: só roda dentro da fila (`sessionPipeline`), uma gravação
    /// por vez. Depois de gravar guarda o mural em `lastPersistedBoard` e avisa `onPersisted`.
    /// - Returns: o erro, se a gravação falhou; o capturado volta para a próxima tentativa, a não ser que haja algo mais novo.
    @discardableResult
    private func write(_ pending: PendingWrite, on domainSession: BoardSession, fromRemote: Bool) async -> (any Error)? {
        let signpost = MuralSignposts.persistence.beginInterval("Autosave")
        defer { MuralSignposts.persistence.endInterval("Autosave", signpost) }
        do {
            var expectedGeneration = await domainSession.generation
            if let board = pending.board, (pending.boardSequence ?? 0) >= deliveredBoardSequence {
                try await domainSession.update(board: board, expectedGeneration: expectedGeneration)
                deliveredBoardSequence = pending.boardSequence ?? deliveredBoardSequence
                expectedGeneration = await domainSession.generation
            }
            if let savedWorkspace = pending.workspace, (pending.workspaceSequence ?? 0) >= deliveredWorkspaceSequence {
                try await domainSession.update(workspace: savedWorkspace, expectedGeneration: expectedGeneration)
                deliveredWorkspaceSequence = pending.workspaceSequence ?? deliveredWorkspaceSequence
            }
            var flushed: Board?
            if await domainSession.isDirty {
                let persisted = try await domainSession.flush()
                // Só apaga a mídia que a versão gravada já não usa; uma exclusão feita
                // durante esta gravação espera a próxima.
                model?.finalizeDeferredDeletions(persistedBoard: persisted.board)
                lastPersistedBoard = persisted.board
                flushed = persisted.board
                adoptPersisted(persisted.manifest)
            }
            generation = await domainSession.generation
            let domainDirty = await domainSession.isDirty
            isDirty = domainDirty || pendingBoard != nil || pendingWorkspace != nil
            error = nil
            autosaveFailed = false
            if let flushed { onPersisted?(flushed, fromRemote) }
            return nil
        } catch {
            let hasNewerBoard = pendingBoardSequence.map { $0 > (pending.boardSequence ?? 0) } ?? false
            if let board = pending.board, !hasNewerBoard {
                pendingBoard = board
                pendingBoardSequence = pending.boardSequence
            }
            let hasNewerWorkspace = pendingWorkspaceSequence.map { $0 > (pending.workspaceSequence ?? 0) } ?? false
            if let savedWorkspace = pending.workspace, !hasNewerWorkspace {
                pendingWorkspace = savedWorkspace
                pendingWorkspaceSequence = pending.workspaceSequence
            }
            isDirty = true
            autosaveFailed = true
            self.error =
                ErrorMessage.specificMessage(for: error).map {
                    String(
                        localized: "Não foi possível salvar o mural: \($0)",
                        comment: "Erro ao gravar o mural no disco: o valor é o motivo, uma frase completa")
                } ?? String(localized: "Não foi possível salvar o mural.", comment: "Erro ao gravar o mural no disco, sem motivo conhecido")
            return error
        }
    }

    private static func destinations(from values: [WorkspaceDestination], board: Board) -> [Destination] {
        values.compactMap { value in
            switch value {
            case .collection(let id):
                guard let item = board.item(id: id), item.kind == .folder else { return nil }
                return .collection(id)
            case .item(let id):
                guard board.item(id: id) != nil else { return nil }
                return .item(id)
            }
        }
    }

    private static func workspaceDestinations(from values: [Destination], board: Board) -> [WorkspaceDestination] {
        values.compactMap { value in
            switch value {
            case .collection(let id):
                guard let item = board.item(id: id), item.kind == .folder else { return nil }
                return .collection(id)
            case .item(let id):
                guard board.item(id: id) != nil else { return nil }
                return .item(id)
            }
        }
    }

    private static func filter(from value: WorkspaceFilter?, path: [Destination], board: Board) -> BoardFilter? {
        guard let value, let filter = BoardFilter(rawValue: value.rawValue),
            BoardFilter.available(at: NavigationLevel(path: path)).contains(filter)
        else { return nil }
        return filter
    }

    private static func workspaceFilter(from value: BoardFilter, path: [Destination], board: Board) -> WorkspaceFilter? {
        guard BoardFilter.available(at: NavigationLevel(path: path)).contains(value) else { return nil }
        return WorkspaceFilter(rawValue: value.rawValue)
    }
}

/// O alvo na pilha de desfazer da entrada "Desenhar" de uma forma solta (`registerShapeCreation`). Um objeto por forma deixa
/// tirar só aquela entrada (`removeAllActions(withTarget:)`); a sessão o guarda, porque o `UndoManager` não retém o alvo.
private final class ShapeCreationToken {}

/// A retenção dos arquivos de uma entrada do desfazer. A closure da entrada a guarda, então ela vive o mesmo que a entrada: o
/// `UndoManager` solta a closure quando a entrada é usada (desfazer ou refazer), passa do limite de níveis (`undoLevels`, contado
/// em grupos da janela inteira), é descartada por uma ação nova (a pilha de refazer) ou sai ao fechar a aba. Ao sair, avisa a
/// sessão. Seguir a vida da entrada, em vez de contar entradas numa fila à parte, acerta mesmo quando um grupo junta várias
/// entradas ou quando outra aba da mesma janela registra as suas.
private final class UndoFileHold {
    private let onRelease: @MainActor (ObjectIdentifier) -> Void

    init(onRelease: @escaping @MainActor (ObjectIdentifier) -> Void) {
        self.onRelease = onRelease
    }

    isolated deinit {
        onRelease(ObjectIdentifier(self))
    }
}
