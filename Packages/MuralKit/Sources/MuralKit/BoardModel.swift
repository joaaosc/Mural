import Foundation
import Observation
import StretchText

/// Estado vivo do mural: carrega do disco, aplica mudanças e grava após cada uma.
///
/// Fica no pacote de domínio para ser testado sem interface; a interface só
/// observa `board` e chama os métodos de alteração.
@MainActor
@Observable
public final class BoardModel {
    private static let derivedCacheEntryLimit = 16
    private static let foldedTextCacheEntryLimit = 128

    public enum Persistence: Sendable, Equatable {
        case immediate
        case deferred
    }

    public internal(set) var board: Board {
        didSet {
            boardRevision &+= 1
            // Com o mesmo armazenamento a comparação é imediata: mexer num cartão não obriga a percorrer os pontos da tinta.
            if oldValue.ink != board.ink { inkBoundsCache = nil }
            rootItemsCache = nil
            rootFolderItemsCache = nil
            freeTextsCache = nil
            rootItemSizesCache = nil
            freeTextSizesCache = nil
            reminderItemsCache = nil
            musicItemsCache = nil
            rootExtentCache = nil
            itemIndexCache = nil
            freeTextIndexCache = nil
            folderChildrenByParentCache = nil
            childrenCache.removeAll(keepingCapacity: true)
            childrenCacheOrder.removeAll(keepingCapacity: true)
            folderDestinationsCache.removeAll(keepingCapacity: true)
            folderDestinationsCacheOrder.removeAll(keepingCapacity: true)
            nonFolderFolderDestinationsCache.removeAll(keepingCapacity: true)
            nonFolderFolderDestinationsCacheOrder.removeAll(keepingCapacity: true)
        }
    }
    /// Revisão monotônica do valor do board, para consumidores que precisam reagir a qualquer mutação
    /// sem comparar estruturalmente todos os cartões e anexos.
    public private(set) var boardRevision: UInt64 = 0
    /// Última falha a mostrar ao usuário (importação, gravação, arquivo corrompido).
    public var lastError: String?
    /// Verdadeiro quando o mural salvo não pôde ser lido nem guardado à parte: nada é
    /// gravado, para não sobrescrever o arquivo original com um mural novo.
    public private(set) var isPersistenceSuspended = false
    /// Verdadeiro quando o mural foi recebido só para ver: quem compartilhou não deu permissão para editar. É a rede de
    /// segurança do modelo: o conteúdo compartilhado não muda nem por um caminho que a interface esqueceu de esconder.
    ///
    /// Com ele ligado, todo método que mudaria o mural não muda nada e devolve o valor de "nada feito" do próprio método
    /// (`nil`, `false`, lista vazia). Nas ações da pessoa, `lastError` explica o motivo; nas automáticas (lembretes, prévias de
    /// link, música) não há aviso. Continuam valendo o que é de cada Mac e o que só limpa arquivos: as frases curtas
    /// (`setKeySentences`), as partes locais das prévias e da capa da música (`SharedFieldPolicy`), `discard`,
    /// `discardNoteImage`, `finalizeDeferredDeletions` e `applyMergedBoard` (o que as outras pessoas mudaram chega mesmo a quem só vê).
    ///
    /// Os métodos que devolvem o cartão criado sem opcional (`createNote`, `createSticky`, `createFolder(named:)` e
    /// `createFreeText`) mantêm a assinatura: devolvem o valor sem pô-lo no mural, porque as telas não os chamam em só leitura.
    ///
    /// O valor posto aqui é a permissão (a janela o põe conforme o iCloud). Com diagramas ilegíveis o mural fica só leitura qualquer
    /// que seja ela: a janela regravaria o arquivo sem eles (`discardUnreadableDiagrams()` é a saída).
    public var isReadOnly: Bool {
        get { isReadOnlyByPermission || unreadableDiagramCount > 0 }
        set { isReadOnlyByPermission = newValue }
    }
    private var isReadOnlyByPermission = false
    /// Quantos diagramas do arquivo não puderam ser lidos (`Board.unreadableDiagramCount`), até a pessoa aceitar perdê-los.
    public private(set) var unreadableDiagramCount = 0
    /// A parte do mural que a janela mostra sem nada por cima, em pontos do mural, lida na hora de pôr um cartão novo com âncora:
    /// ele nasce inteiro nela quando há vaga (`BoardLayout.importPositions(within:)`). Uma função, e não um valor, para a janela
    /// não gravar nada a cada passo da rolagem; `nil` (sem janela, ou sem medida) deixa só a vaga mais perto da âncora.
    @ObservationIgnored public var visibleArea: (@MainActor () -> BoardRect?)?

    @ObservationIgnored let store: BoardStore
    @ObservationIgnored let importer: ItemImporter
    @ObservationIgnored let persistence: Persistence
    @ObservationIgnored private var deferredDeletions: Set<String> = []
    /// Arquivos que ficam no disco mesmo sem cartão que os cite, porque um desfazer ainda pode devolver o cartão (`holdFiles`).
    @ObservationIgnored private var heldFileNames: Set<String> = []
    @ObservationIgnored private var rootItemsCache: [BoardItem]?
    @ObservationIgnored private var rootFolderItemsCache: [BoardItem]?
    @ObservationIgnored private var freeTextsCache: [BoardFreeText]?
    @ObservationIgnored private var rootItemSizesCache: [UUID: BoardSize]?
    @ObservationIgnored private var freeTextSizesCache: [UUID: BoardSize]?
    /// O que se sabe da dobra de uma nota, com o texto, as frases curtas e a escolha de dobrar de que saiu. Só vale enquanto os
    /// três forem os mesmos: por isso sobrevive às mudanças do `board` em outros cartões, e texto, frases ou dobra novos a refazem.
    /// Cada parte é calculada na primeira vez que alguém a pede.
    private struct FoldedTextEntry {
        let text: String
        let keySentences: KeySentenceRecord?
        /// `false` com a dobra desligada: a dobra, o contorno e o começo da nota são outros.
        let folds: Bool
        /// A dobra do texto inteiro (`foldedText(for:)`).
        var full: FoldResult?
        /// Os blocos do texto, lidos uma vez, para medir a miniatura em qualquer quadro.
        var outline: NoteCardPreview.Outline?
        /// O selo conta inclusive as linhas fora do quadro. Só recalcular quando a geometria ou o título mudar.
        var preview: (title: String, width: Double, height: Double, value: NoteCardPreview.Folded)?
        /// Se as frases curtas valem para o texto inteiro (o hash é do texto todo).
        var recordMatchesText: Bool?
        /// A dobra só do começo de uma nota longa, com o número de blocos que ela cobre.
        var head: (blocks: Int, limited: Bool, result: FoldResult)?
    }
    @ObservationIgnored private var foldedTextCache: [UUID: FoldedTextEntry] = [:]
    @ObservationIgnored private var foldedTextCacheOrder: [UUID] = []
    /// Quantas dobras foram de fato calculadas (e não reaproveitadas do cache). Os testes conferem o reaproveitamento por aqui.
    @ObservationIgnored private(set) var foldComputations = 0
    @ObservationIgnored private var reminderItemsCache: [BoardItem]?
    @ObservationIgnored var musicItemsCache: [BoardItem]?
    @ObservationIgnored private var rootExtentCache: BoardSize?
    /// A caixa da tinta (`InkGeometry.boundingRect`), guardada até a tinta mudar; o `.some(nil)` guarda "sem tinta".
    @ObservationIgnored private(set) var inkBoundsCache: BoardRect??
    @ObservationIgnored private var itemIndexCache: [UUID: Int]?
    @ObservationIgnored private var freeTextIndexCache: [UUID: Int]?
    @ObservationIgnored private var folderChildrenByParentCache: [UUID: [BoardItem]]?
    @ObservationIgnored private var childrenCache: [UUID: [BoardItem]] = [:]
    @ObservationIgnored private var childrenCacheOrder: [UUID] = []
    @ObservationIgnored private var folderDestinationsCache: [UUID: [FolderDestination]] = [:]
    @ObservationIgnored private var folderDestinationsCacheOrder: [UUID] = []
    /// Cartões que não são pastas só diferem no destino pela pasta pai; agrupa esses resultados sem
    /// multiplicar uma lista de destinos grande por cartão.
    @ObservationIgnored private var nonFolderFolderDestinationsCache: [UUID?: [FolderDestination]] = [:]
    @ObservationIgnored private var nonFolderFolderDestinationsCacheOrder: [UUID?] = []

    /// - Parameter seedIfEmpty: na primeira abertura, começa com o mural de exemplo.
    public init(store: BoardStore, seedIfEmpty: Bool = true, persistence: Persistence = .immediate) {
        self.store = store
        self.importer = ItemImporter(itemsDirectory: store.itemsDirectory)
        self.persistence = persistence
        let empty = seedIfEmpty ? SampleBoard.make() : Board()
        do {
            if let loaded = try store.load() {
                board = loaded
                suspendIfDiagramsWereUnreadable()
            } else {
                board = empty
                persist()
            }
        } catch BoardStoreError.corruptedFile {
            board = empty
            do {
                let moved = try store.quarantineCorruptedFile()
                lastError = String(
                    localized: "O mural salvo estava ilegível e foi guardado como \(moved.lastPathComponent). Um mural novo foi criado.",
                    bundle: #bundle,
                    comment:
                        "Aviso ao abrir: o arquivo do mural estava danificado e foi posto de lado. O valor é o novo nome desse arquivo. «mural» é o quadro de cartões do app."
                )
                persist()
            } catch {
                isPersistenceSuspended = true
                lastError = String(
                    localized: "O mural salvo está ilegível e não pôde ser guardado à parte. Nada será gravado até isso ser resolvido.",
                    bundle: #bundle,
                    comment:
                        "Aviso ao abrir: o arquivo do mural está danificado e nem pôde ser posto de lado. «mural» é o quadro de cartões do app."
                )
            }
        } catch {
            board = empty
            isPersistenceSuspended = true
            lastError =
                switch ErrorMessage.specificMessage(for: error) {
                case let reason?:
                    String(
                        localized: "Não foi possível abrir o mural salvo. \(reason) Nada será gravado para não sobrescrevê-lo.",
                        bundle: #bundle,
                        comment:
                            "Aviso ao abrir um mural. O valor é o motivo, uma frase completa já traduzida. «mural» é o quadro de cartões do app."
                    )
                case nil:
                    String(
                        localized: "Não foi possível abrir o mural salvo. Nada será gravado para não sobrescrevê-lo.",
                        bundle: #bundle,
                        comment: "Aviso ao abrir um mural, sem motivo específico. «mural» é o quadro de cartões do app.")
                }
        }
    }

    /// Creates a UI adapter from a snapshot already loaded by a `BoardSession`.
    /// Deferred persistence lets the session own revisions and atomic flushes.
    public init(board: Board, store: BoardStore, persistence: Persistence = .immediate) {
        self.store = store
        self.importer = ItemImporter(itemsDirectory: store.itemsDirectory)
        self.persistence = persistence
        self.board = board
        suspendIfDiagramsWereUnreadable()
    }

    /// Um diagrama que a leitura descartou sumiria do arquivo na primeira gravação: o mural abre e mostra o resto, mas nada é
    /// gravado nem editado até a pessoa decidir (`discardUnreadableDiagrams()`).
    private func suspendIfDiagramsWereUnreadable() {
        guard board.unreadableDiagramCount > 0 else { return }
        isPersistenceSuspended = true
        unreadableDiagramCount = board.unreadableDiagramCount
        lastError = Self.unreadableDiagramsMessage(count: unreadableDiagramCount)
    }

    static func unreadableDiagramsMessage(count: Int) -> String {
        String(
            localized:
                "\(count) diagramas deste mural não puderam ser lidos (arquivo de uma versão mais nova ou alterado fora do Buvard). Para não perdê-los, nada é gravado. Em Informações do Mural, dá para removê-los e voltar a editar.",
            bundle: #bundle,
            comment:
                "Aviso ao abrir um mural com diagramas que não puderam ser lidos. O valor é a quantidade (plural). «mural» é o quadro de cartões do app. «Informações do Mural» é o nome do painel do menu Arquivo."
        )
    }

    /// A saída que a pessoa escolhe: os diagramas que não puderam ser lidos ficam para trás e o mural volta a gravar, sem eles.
    /// Só vale para a suspensão causada por eles; com gravação imediata, o arquivo é regravado na hora.
    /// - Returns: `false` se não havia diagrama ilegível ou se a gravação falhou (o mural continua protegido; `lastError` explica).
    @discardableResult
    public func discardUnreadableDiagrams() -> Bool {
        guard unreadableDiagramCount > 0 else { return false }
        var updated = board
        updated.unreadableDiagramCount = 0
        // Sem os diagramas que não foram lidos, o mural pode voltar a uma versão que as builds anteriores abrem.
        updated.formatVersion = updated.requiredFormatVersion
        if persistence == .immediate {
            do { try store.save(updated) } catch {
                lastError =
                    switch ErrorMessage.specificMessage(for: error) {
                    case let reason?:
                        String(
                            localized: "Não foi possível gravar o mural sem os diagramas ilegíveis: \(reason)", bundle: #bundle,
                            comment:
                                "Aviso ao descartar diagramas ilegíveis. O valor é o motivo, uma frase completa já traduzida. «mural» é o quadro de cartões do app."
                        )
                    case nil:
                        String(
                            localized: "Não foi possível gravar o mural sem os diagramas ilegíveis.", bundle: #bundle,
                            comment: "Aviso ao descartar diagramas ilegíveis, sem motivo específico. «mural» é o quadro de cartões do app.")
                    }
                return false
            }
        }
        if lastError == Self.unreadableDiagramsMessage(count: unreadableDiagramCount) { lastError = nil }
        board = updated
        unreadableDiagramCount = 0
        isPersistenceSuspended = false
        return true
    }

    // MARK: Leitura

    public var rootItems: [BoardItem] {
        let currentBoard = board
        if let rootItemsCache { return rootItemsCache }
        let rootItems = currentBoard.rootItems
        rootItemsCache = rootItems
        return rootItems
    }

    /// Pastas soltas no mural, memoizadas para que os menus de movimento não refiltrem
    /// `rootItems` a cada cartão durante a mesma revisão do board.
    private var rootFolderItems: [BoardItem] {
        if let rootFolderItemsCache { return rootFolderItemsCache }
        let folders = rootItems.filter { $0.kind == .folder }
        rootFolderItemsCache = folders
        return folders
    }

    public var freeTexts: [BoardFreeText] {
        let currentBoard = board
        if let freeTextsCache { return freeTextsCache }
        let freeTexts = currentBoard.freeTexts
        freeTextsCache = freeTexts
        return freeTexts
    }

    /// Tamanhos dos cartões soltos, memoizados enquanto o `board` não muda.
    /// O canvas consulta o mapa em várias recomposições durante rolagem e zoom;
    /// manter o derivado junto ao modelo evita repetir `BoardLayout.size(of:)` em
    /// cada ciclo sem carregar dimensões entre revisões diferentes.
    public var rootItemSizes: [UUID: BoardSize] {
        materializeSizeSnapshots().rootItemSizes
    }

    /// Tamanhos dos textos livres do mural, memoizados enquanto o `board` não muda.
    public var freeTextSizes: [UUID: BoardSize] {
        materializeSizeSnapshots().freeTextSizes
    }

    /// Extensão ocupada pelo mural solto, memoizada enquanto o `board` não muda.
    /// O getter ainda lê `board` antes do cache para manter a dependência observável.
    public var rootExtent: BoardSize {
        let _ = board
        if let rootExtentCache { return rootExtentCache }
        let items = rootItems
        let itemSizes = rootItemSizesCache
        let extent: (width: Double, height: Double)
        if let itemSizes, itemSizes.count == items.count {
            var cachedExtent = (width: 0.0, height: 0.0)
            for item in items {
                guard let size = itemSizes[item.id] else { continue }
                cachedExtent.width = max(cachedExtent.width, item.position.x + size.width)
                cachedExtent.height = max(cachedExtent.height, item.position.y + size.height)
            }
            extent = cachedExtent
        } else {
            extent = BoardLayout.extent(of: items)
        }
        let texts = freeTexts
        let freeTextSizes = freeTextSizesCache
        let fullExtent: (width: Double, height: Double)
        if let freeTextSizes, freeTextSizes.count == texts.count {
            var cachedFullExtent = extent
            for freeText in texts {
                guard let size = freeTextSizes[freeText.id] else { continue }
                cachedFullExtent.width = max(cachedFullExtent.width, freeText.position.x + size.width)
                cachedFullExtent.height = max(cachedFullExtent.height, freeText.position.y + size.height)
            }
            fullExtent = cachedFullExtent
        } else {
            var uncachedFullExtent = extent
            for freeText in texts {
                let size = BoardLayout.size(of: freeText)
                uncachedFullExtent.width = max(uncachedFullExtent.width, freeText.position.x + size.width)
                uncachedFullExtent.height = max(uncachedFullExtent.height, freeText.position.y + size.height)
            }
            fullExtent = uncachedFullExtent
        }
        var result = BoardSize(width: fullExtent.width, height: fullExtent.height)
        // A tinta também ocupa o mural: sem ela, um traço longe dos cartões ficaria fora da área que dá para rolar.
        if let inkRect = inkBounds {
            result.width = max(result.width, inkRect.maxX)
            result.height = max(result.height, inkRect.maxY)
        }
        for diagram in board.diagrams {
            guard let bounds = diagram.bounds else { continue }
            result.width = max(result.width, bounds.maxX)
            result.height = max(result.height, bounds.maxY)
        }
        rootExtentCache = result
        return result
    }

    /// A caixa de todos os traços, calculada uma vez por mudança da tinta (o cache sobrevive às mudanças de cartões e textos).
    /// `nil` sem tinta. O getter lê `board` antes do cache para manter a dependência observável.
    public var inkBounds: BoardRect? {
        let _ = board
        if let cached = inkBoundsCache { return cached }
        let bounds = InkGeometry.boundingRect(of: board.ink)
        inkBoundsCache = .some(bounds)
        return bounds
    }

    /// Materializa os dois mapas de dimensões na mesma revisão do board.
    /// IDs repetidos conservam a primeira dimensão observada, sem tornar a leitura fatal.
    private func materializeSizeSnapshots() -> (
        rootItemSizes: [UUID: BoardSize], freeTextSizes: [UUID: BoardSize]
    ) {
        if let rootItemSizesCache, let freeTextSizesCache {
            return (rootItemSizesCache, freeTextSizesCache)
        }

        var itemSizes = rootItemSizesCache ?? [:]
        if rootItemSizesCache == nil {
            let items = rootItems
            itemSizes.reserveCapacity(items.count)
            for item in items where itemSizes[item.id] == nil {
                let size = BoardLayout.size(of: item)
                itemSizes[item.id] = BoardSize(width: size.width, height: size.height)
            }
        }

        var textSizes = freeTextSizesCache ?? [:]
        if freeTextSizesCache == nil {
            let texts = freeTexts
            textSizes.reserveCapacity(texts.count)
            for freeText in texts where textSizes[freeText.id] == nil {
                let size = BoardLayout.size(of: freeText)
                textSizes[freeText.id] = BoardSize(width: size.width, height: size.height)
            }
        }

        rootItemSizesCache = itemSizes
        freeTextSizesCache = textSizes
        return (itemSizes, textSizes)
    }

    public func children(of folderID: UUID) -> [BoardItem] {
        let currentBoard = board
        if let cached = childrenCache[folderID] { return cached }
        let children: [BoardItem]
        if let grouped = folderChildrenByParentCache {
            children = grouped[folderID] ?? []
        } else {
            children = currentBoard.children(of: folderID)
        }
        if childrenCache.count >= Self.derivedCacheEntryLimit, let evicted = childrenCacheOrder.first {
            childrenCache.removeValue(forKey: evicted)
            childrenCacheOrder.removeFirst()
        }
        childrenCache[folderID] = children
        childrenCacheOrder.append(folderID)
        return children
    }
    /// Lookup by UUID uses a lazy index for the current board revision. The first
    /// occurrence wins, matching `Board.item(id:)` even if corrupted data repeats an ID.
    public func item(id: UUID) -> BoardItem? {
        let currentBoard = board
        if itemIndexCache == nil {
            var index: [UUID: Int] = [:]
            index.reserveCapacity(currentBoard.items.count)
            for (offset, item) in currentBoard.items.enumerated() {
                if index[item.id] == nil { index[item.id] = offset }
            }
            itemIndexCache = index
        }
        guard let offset = itemIndexCache?[id], currentBoard.items.indices.contains(offset) else { return nil }
        return currentBoard.items[offset]
    }
    /// Destinos memoizados enquanto o board não muda. Menus e gestos podem pedir os destinos de vários cartões
    /// durante a mesma avaliação; o cálculo puro de `Board` continua disponível para snapshots independentes.
    public func folderDestinations(for id: UUID) -> [FolderDestination] {
        let currentBoard = board
        if let cached = folderDestinationsCache[id] { return cached }
        guard let moving = item(id: id) else { return [] }
        if moving.kind != .folder, let cached = nonFolderFolderDestinationsCache[moving.parentID] {
            return cached
        }
        let destinations = currentBoard.folderDestinations(
            for: id,
            moving: moving,
            byParent: folderChildrenByParent(for: currentBoard),
            rootFolderItems: rootFolderItems)
        if moving.kind != .folder {
            let parentID = moving.parentID
            if nonFolderFolderDestinationsCache.count >= Self.derivedCacheEntryLimit,
                let evicted = nonFolderFolderDestinationsCacheOrder.first
            {
                nonFolderFolderDestinationsCache.removeValue(forKey: evicted)
                nonFolderFolderDestinationsCacheOrder.removeFirst()
            }
            nonFolderFolderDestinationsCache[parentID] = destinations
            nonFolderFolderDestinationsCacheOrder.append(parentID)
            return destinations
        }
        if folderDestinationsCache.count >= Self.derivedCacheEntryLimit, let evicted = folderDestinationsCacheOrder.first {
            folderDestinationsCache.removeValue(forKey: evicted)
            folderDestinationsCacheOrder.removeFirst()
        }
        folderDestinationsCache[id] = destinations
        folderDestinationsCacheOrder.append(id)
        return destinations
    }

    /// Índice da hierarquia compartilhado pelos menus de todos os cartões da mesma revisão do board.
    /// A ordenação é a mesma de `Board.children(of:)`; o cache é descartado em qualquer mutação.
    private func folderChildrenByParent(for currentBoard: Board) -> [UUID: [BoardItem]] {
        if let folderChildrenByParentCache { return folderChildrenByParentCache }
        var grouped: [UUID: [BoardItem]] = [:]
        for item in currentBoard.items {
            if let parentID = item.parentID {
                grouped[parentID, default: []].append(item)
            }
        }
        for parentID in grouped.keys {
            grouped[parentID]?.sort(by: Board.isCreatedBefore)
        }
        folderChildrenByParentCache = grouped
        return grouped
    }
    /// Lookup de texto livre por UUID usando um índice lazy da revisão atual do board.
    /// A primeira ocorrência vence, como em `Board.freeText(id:)` mesmo em dados corrompidos.
    public func freeText(id: UUID) -> BoardFreeText? {
        let currentBoard = board
        if freeTextIndexCache == nil {
            var index: [UUID: Int] = [:]
            index.reserveCapacity(currentBoard.freeTexts.count)
            for (offset, freeText) in currentBoard.freeTexts.enumerated() {
                if index[freeText.id] == nil { index[freeText.id] = offset }
            }
            freeTextIndexCache = index
        }
        guard let offset = freeTextIndexCache?[id], currentBoard.freeTexts.indices.contains(offset) else { return nil }
        return currentBoard.freeTexts[offset]
    }

    /// Resultado dobrado de uma nota ou checklist, memoizado por cartão enquanto o texto e as frases curtas dele forem os
    /// mesmos. `CardView` pode ser reavaliado muitas vezes durante rolagem, e o `board` muda a cada arrasto ou captura;
    /// segmentar e dobrar de novo um texto que não mudou não altera o desenho e custa o mural inteiro de notas.
    public func foldedText(for item: BoardItem) -> FoldResult? {
        guard let source = NoteFolding.source(of: item) else { return nil }
        var entry = foldEntry(for: item, source: source, folds: true)
        if let full = entry.full { return full }
        let result = NoteFolding.fold(source, record: item.keySentences)
        foldComputations &+= 1
        entry.full = result
        storeFoldEntry(entry, for: item.id)
        return result
    }

    /// A dobra da nota para a miniatura de `width` × `height` pt (a área do texto, sem o respiro do papel). Uma nota que cabe
    /// é dobrada inteira, como em `foldedText(for:)`. Uma longa dobra só o começo (`NoteCardPreview`) e diz quantas linhas
    /// ficaram de fora: montar o Markdown de uma nota enorme só para o quadro recortar o excesso é o custo que isto evita.
    /// Vale a mesma memória de `foldedText(for:)`: texto e frases curtas iguais reaproveitam o que já foi feito. Com `folds` falso
    /// (a dobra desligada pelo ajuste ou só nesta nota), a nota vai toda à vista, com a sua própria entrada na memória.
    public func foldedPreview(for item: BoardItem, width: Double, height: Double, folds: Bool = true) -> NoteCardPreview.Folded? {
        guard let source = NoteFolding.source(of: item) else { return nil }
        var entry = foldEntry(for: item, source: source, folds: folds)
        if let preview = entry.preview, preview.width == width, preview.height == height, preview.title == item.title {
            return preview.value
        }
        let outline: NoteCardPreview.Outline
        if let cached = entry.outline {
            outline = cached
        } else {
            outline = NoteCardPreview.Outline(source, folds: folds)
            entry.outline = outline
        }
        let measure = outline.measure(title: item.title, width: width, height: height, metrics: .miniature, reserveSeal: true)
        // Em múltiplos de 4 blocos, para uma animação de tamanho não refazer a dobra a cada quadro.
        let blocks = min(outline.blocks.count, (measure.headBlocks + 3) / 4 * 4)
        let result: FoldResult
        // Um log sem linhas em branco pode formar um único parágrafo de milhares de linhas.
        let limit = 16_384
        let limitPreview = measure.isCut && source.utf8.count > limit
        if blocks >= outline.blocks.count && !limitPreview {
            if let full = entry.full {
                result = full
            } else {
                result = folds ? NoteFolding.fold(source, record: item.keySentences) : NoteFolding.unfolded(source)
                foldComputations &+= 1
                entry.full = result
            }
        } else if let head = entry.head, head.blocks == blocks, head.limited == limitPreview {
            result = head.result
        } else {
            let matches = entry.recordMatchesText ?? (item.keySentences?.matches(source) ?? false)
            let head = outline.head(of: source, blocks: blocks)
            result = NoteCardPreview.foldHead(
                limitPreview ? String(head.prefix(limit)) : head, keySentences: item.keySentences, recordMatchesFullText: matches,
                folds: folds)
            foldComputations &+= 1
            entry.recordMatchesText = matches
            entry.head = (blocks, limitPreview, result)
        }
        let preview = NoteCardPreview.Folded(fold: result, hiddenLines: measure.hiddenLines)
        entry.preview = (item.title, width, height, preview)
        storeFoldEntry(entry, for: item.id)
        return preview
    }

    /// A entrada guardada do cartão, se ainda vale para o texto, as frases e a dobra dele; senão, uma entrada nova e vazia.
    private func foldEntry(for item: BoardItem, source: String, folds: Bool) -> FoldedTextEntry {
        if let cached = foldedTextCache[item.id], cached.folds == folds, cached.text == source,
            cached.keySentences == item.keySentences
        {
            return cached
        }
        return FoldedTextEntry(text: source, keySentences: item.keySentences, folds: folds)
    }

    private func storeFoldEntry(_ entry: FoldedTextEntry, for id: UUID) {
        // Uma entrada velha do mesmo cartão é trocada no lugar; só a entrada nova de um cartão ocupa vaga na ordem de saída.
        if foldedTextCache[id] == nil {
            if foldedTextCache.count >= Self.foldedTextCacheEntryLimit,
                let evicted = foldedTextCacheOrder.first
            {
                foldedTextCache.removeValue(forKey: evicted)
                foldedTextCacheOrder.removeFirst()
            }
            foldedTextCacheOrder.append(id)
        }
        foldedTextCache[id] = entry
    }

    public func fileURL(for item: BoardItem) -> URL? { importer.fileURL(for: item) }

    /// URL de uma imagem citada numa nota, em `Items/`; `nil` se o nome não for de anexo seguro.
    public func noteImageURL(named name: String) -> URL? {
        guard NoteImageMarkup.isAttachmentName(name) else { return nil }
        return importer.itemsDirectory.appendingPathComponent(name)
    }

    // MARK: Entrada de conteúdo

    /// Copia arquivos para a pasta de itens e cria um cartão para cada um.
    /// Arquivos que falham são pulados e relatados em `lastError`.
    @discardableResult
    public func importFiles(_ urls: [URL], into parentID: UUID? = nil, at anchor: BoardPoint? = nil) -> [BoardItem] {
        guard !isReadOnly else { return refuseEdit([]) }
        var imported: [BoardItem] = []
        imported.reserveCapacity(urls.count)
        var failures: [String] = []
        var reasons: [String] = []
        failures.reserveCapacity(urls.count)
        for url in urls {
            do {
                let item = try importer.importFile(at: url, parentID: parentID)
                imported.append(item)
            } catch {
                failures.append(url.lastPathComponent)
                reasons.append(Self.importFailureReason(error))
            }
        }
        let created = insertBatch(imported, anchor: anchor)
        if !failures.isEmpty {
            lastError = Self.importFailureMessage(names: failures, reasons: reasons)
        }
        if !created.isEmpty { persist() }
        return created
    }

    @discardableResult
    public func importText(_ text: String, into parentID: UUID? = nil, at anchor: BoardPoint? = nil) -> BoardItem? {
        guard !isReadOnly else { return refuseEdit(nil) }
        guard let item = try? importer.importText(text, parentID: parentID) else { return nil }
        let placed = insert(item, anchor: anchor)
        persist()
        return placed
    }

    /// Imagem ou outro conteúdo que chegou como dados (sem arquivo de origem).
    @discardableResult
    public func importData(
        _ data: Data, fileExtension: String, kind: ItemKind, title: String, into parentID: UUID? = nil, anchor: BoardPoint? = nil
    ) -> BoardItem? {
        guard !isReadOnly else { return refuseEdit(nil) }
        do {
            let item = try importer.importData(data, fileExtension: fileExtension, kind: kind, title: title, parentID: parentID)
            let placed = insert(item, anchor: anchor)
            persist()
            return placed
        } catch {
            lastError = String(
                localized: "Não foi possível guardar o conteúdo colado.", bundle: #bundle,
                comment: "Aviso ao colar uma imagem ou outro conteúdo que não pôde ser gravado.")
            return nil
        }
    }

    // MARK: Entrada de conteúdo fora do Main Actor

    /// Cartões já copiados para `Items/`, ainda fora do board, e os nomes que falharam.
    public struct PreparedImport: Sendable {
        public let items: [BoardItem]
        public let failures: [String]
        /// O motivo de cada falha, na mesma ordem de `failures`; vazio quando não se sabe.
        public internal(set) var reasons: [String] = []
        /// Avisos de arquivos que entraram, mas não como a pessoa esperaria: linhas de fora, planilha que virou referência.
        public internal(set) var notices: [String] = []
        /// Arquivos com mais de uma planilha à vista: quem importa pergunta qual entra (`addTable`).
        public internal(set) var workbooks: [Workbook] = []
    }

    /// "Não foi possível importar: a.zip (tipo de arquivo não aceito)." Sem o motivo, só o nome.
    public nonisolated static func importFailureMessage(names: [String], reasons: [String]) -> String {
        let items = names.enumerated().map { index, name in
            reasons.indices.contains(index) && !reasons[index].isEmpty ? "\(name) (\(reasons[index]))" : name
        }
        let list = items.joined(separator: ", ")
        return String(
            localized: "Não foi possível importar: \(list).", bundle: #bundle,
            comment:
                "Aviso ao importar arquivos. O valor é a lista dos arquivos que falharam, separados por vírgula; cada um pode trazer o motivo entre parênteses."
        )
    }

    /// O motivo em palavras da pessoa para um arquivo que não entrou.
    nonisolated static func importFailureReason(_ error: any Error) -> String {
        guard let importError = error as? ImportError else {
            return String(
                localized: "não foi possível ler ou copiar o arquivo", bundle: #bundle,
                comment: "Motivo curto, em minúsculas, que aparece entre parênteses depois do nome de um arquivo que não foi importado.")
        }
        switch importError {
        case .fileNotFound:
            return String(
                localized: "o arquivo não foi encontrado", bundle: #bundle,
                comment: "Motivo curto, em minúsculas, que aparece entre parênteses depois do nome de um arquivo que não foi importado.")
        case .unsupportedType:
            return String(
                localized: "tipo de arquivo não aceito", bundle: #bundle,
                comment: "Motivo curto, em minúsculas, que aparece entre parênteses depois do nome de um arquivo que não foi importado.")
        case .emptyText:
            return String(
                localized: "sem conteúdo", bundle: #bundle,
                comment: "Motivo curto, em minúsculas, que aparece entre parênteses depois do nome de um arquivo que não foi importado.")
        case .protectedBook:
            return String(
                localized: "livro protegido", bundle: #bundle,
                comment:
                    "Motivo curto, em minúsculas, que aparece entre parênteses depois do nome de um livro EPUB que não foi importado (proteção DRM)."
            )
        case .fixedLayoutBook:
            return String(
                localized: "livro de layout fixo, que o Buvard ainda não abre", bundle: #bundle,
                comment: "Motivo curto, em minúsculas, que aparece entre parênteses depois do nome de um livro EPUB que não foi importado.")
        case .unreadableBook:
            return String(
                localized: "livro danificado ou incompleto", bundle: #bundle,
                comment: "Motivo curto, em minúsculas, que aparece entre parênteses depois do nome de um livro EPUB que não foi importado.")
        }
    }

    /// A file whose content type was supplied by the provider rather than
    /// inferred from a temporary filename.
    public struct TypedFile: Sendable, Equatable {
        public let url: URL
        public let contentTypeIdentifier: String
        public let title: String?

        public init(url: URL, contentTypeIdentifier: String, title: String? = nil) {
            self.url = url
            self.contentTypeIdentifier = contentTypeIdentifier
            self.title = title
        }
    }

    /// Copia os arquivos e inspeciona as imagens fora do Main Actor: um vídeo grande
    /// não congela a janela. Nada entra no board até `commit(_:into:)`.
    /// Num mural só para ver (`isReadOnly`) não grava arquivo nenhum e devolve a importação vazia.
    public func prepareFiles(_ urls: [URL], parentID: UUID? = nil) async -> PreparedImport {
        guard !isReadOnly else { return refuseEdit(PreparedImport(items: [], failures: [])) }
        return await Self.copyFiles(urls, parentID: parentID, importer: importer)
    }

    /// Copies files whose uniform type is already known, preserving the
    /// provider's classification through staging and commit.
    /// Num mural só para ver (`isReadOnly`) não grava arquivo nenhum e devolve a importação vazia.
    public func prepareTypedFiles(_ files: [TypedFile], parentID: UUID? = nil) async -> PreparedImport {
        guard !isReadOnly else { return refuseEdit(PreparedImport(items: [], failures: [])) }
        guard !Task.isCancelled else { return PreparedImport(items: [], failures: []) }
        return await Self.copyTypedFiles(files, parentID: parentID, importer: importer)
    }

    /// Grava dados colados (imagem, PDF) fora do Main Actor.
    /// Num mural só para ver (`isReadOnly`) não grava arquivo nenhum e devolve a importação vazia.
    public func prepareData(
        _ data: Data, fileExtension: String, kind: ItemKind, title: String, parentID: UUID? = nil
    ) async -> PreparedImport {
        guard !isReadOnly else { return refuseEdit(PreparedImport(items: [], failures: [])) }
        return await Self.writeData(
            data, fileExtension: fileExtension, kind: kind, title: title, parentID: parentID, importer: importer)
    }

    /// Grava uma imagem colada numa nota (dados em memória) fora do Main Actor.
    /// O arquivo fica em `Items/` sem ser citado: `addNoteAttachment` o liga à nota e `discardNoteImage` o apaga.
    /// Num mural só para ver (`isReadOnly`) não grava arquivo nenhum e devolve `nil`.
    public func prepareNoteImage(data: Data, fileExtension: String) async -> NoteAttachment? {
        guard !isReadOnly else { return refuseEdit(nil) }
        return await Self.writeNoteImage(data: data, fileExtension: fileExtension, importer: importer)
    }

    /// Copia uma imagem do disco para `Items/` fora do Main Actor, para colar numa nota.
    /// Num mural só para ver (`isReadOnly`) não copia arquivo nenhum e devolve `nil`.
    public func prepareNoteImage(fileAt url: URL) async -> NoteAttachment? {
        guard !isReadOnly else { return refuseEdit(nil) }
        return await Self.copyNoteImage(fileAt: url, importer: importer)
    }

    /// Insere no board os cartões preparados. A pasta de destino é conferida de novo:
    /// se ela sumiu durante a cópia, o conteúdo vai para o mural em vez de ficar órfão.
    /// Num mural só para ver (`isReadOnly`), que pode ter passado a ser assim durante a cópia, recusa e apaga os arquivos
    /// preparados, para não deixar órfãos em `Items/`.
    @discardableResult
    public func commit(_ prepared: PreparedImport, into parentID: UUID? = nil, at anchor: BoardPoint? = nil) -> [BoardItem] {
        guard !isReadOnly else {
            discard(prepared)
            return refuseEdit([])
        }
        let folderExists = parentID.map { item(id: $0)?.kind == .folder } ?? true
        var items = prepared.items
        if !folderExists {
            for index in items.indices {
                items[index].parentID = nil
            }
        }
        let created = insertBatch(items, anchor: anchor)
        let failure = prepared.failures.isEmpty ? [] : [Self.importFailureMessage(names: prepared.failures, reasons: prepared.reasons)]
        if !failure.isEmpty || !prepared.notices.isEmpty { lastError = (failure + prepared.notices).joined(separator: " ") }
        if !created.isEmpty { persist() }
        return created
    }

    /// Apaga os arquivos de uma importação que não vai mais entrar no board (a janela
    /// fechou ou mudou durante a cópia), para não deixar órfãos em `Items/`.
    public func discard(_ prepared: PreparedImport) {
        for item in prepared.items {
            importer.removeFile(of: item)
        }
    }

    @concurrent
    private nonisolated static func writeNoteImage(
        data: Data, fileExtension: String, importer: ItemImporter
    ) async -> NoteAttachment? {
        let signpost = MuralSignposts.importing.beginInterval("Gravar imagem da nota")
        defer { MuralSignposts.importing.endInterval("Gravar imagem da nota", signpost) }
        return try? importer.importNoteImage(data: data, fileExtension: fileExtension)
    }

    @concurrent
    private nonisolated static func copyNoteImage(fileAt url: URL, importer: ItemImporter) async -> NoteAttachment? {
        let signpost = MuralSignposts.importing.beginInterval("Copiar imagem da nota")
        defer { MuralSignposts.importing.endInterval("Copiar imagem da nota", signpost) }
        return try? importer.importNoteImage(fileAt: url)
    }

    @concurrent
    private nonisolated static func copyFiles(
        _ urls: [URL], parentID: UUID?, importer: ItemImporter
    ) async -> PreparedImport {
        let signpost = MuralSignposts.importing.beginInterval("Copiar arquivos")
        defer { MuralSignposts.importing.endInterval("Copiar arquivos", signpost) }
        var items: [BoardItem] = []
        items.reserveCapacity(urls.count)
        var failures: [String] = []
        var reasons: [String] = []
        var notices: [String] = []
        var workbooks: [Workbook] = []
        failures.reserveCapacity(urls.count)
        for url in urls {
            // Cancelada (a pessoa ou a janela fechando): para aqui; os já copiados voltam e quem chamou os descarta.
            guard !Task.isCancelled else { break }
            var notice: String?
            switch readTable(at: url, parentID: parentID) {
            case .table(let item, let warning):
                items.append(item)
                if let warning { notices.append(warning) }
                continue
            case .workbook(let workbook):
                workbooks.append(workbook)
                continue
            case .rejected(let reason):
                failures.append(url.lastPathComponent)
                reasons.append(reason)
                continue
            case .unreadable(let warning): notice = warning
            case .notATable: break
            }
            do {
                items.append(try importer.importFile(at: url, parentID: parentID))
                if let notice { notices.append(notice) }
            } catch {
                failures.append(url.lastPathComponent)
                reasons.append(importFailureReason(error))
            }
        }
        return PreparedImport(items: items, failures: failures, reasons: reasons, notices: notices, workbooks: workbooks)
    }

    @concurrent
    private nonisolated static func copyTypedFiles(
        _ files: [TypedFile], parentID: UUID?, importer: ItemImporter
    ) async -> PreparedImport {
        let signpost = MuralSignposts.importing.beginInterval("Copiar arquivos tipados")
        defer { MuralSignposts.importing.endInterval("Copiar arquivos tipados", signpost) }
        var items: [BoardItem] = []
        items.reserveCapacity(files.count)
        var failures: [String] = []
        var reasons: [String] = []
        failures.reserveCapacity(files.count)
        for file in files {
            guard !Task.isCancelled else { break }
            do {
                try Task.checkCancellation()
                items.append(
                    try importer.importFile(
                        at: file.url,
                        contentTypeIdentifier: file.contentTypeIdentifier,
                        title: file.title,
                        parentID: parentID))
                try Task.checkCancellation()
            } catch is CancellationError {
                break
            } catch {
                failures.append(file.title ?? file.url.lastPathComponent)
                reasons.append(importFailureReason(error))
            }
        }
        return PreparedImport(items: items, failures: failures, reasons: reasons)
    }

    @concurrent
    private nonisolated static func writeData(
        _ data: Data, fileExtension: String, kind: ItemKind, title: String, parentID: UUID?, importer: ItemImporter
    ) async -> PreparedImport {
        let signpost = MuralSignposts.importing.beginInterval("Gravar conteúdo colado")
        defer { MuralSignposts.importing.endInterval("Gravar conteúdo colado", signpost) }
        do {
            let item = try importer.importData(
                data, fileExtension: fileExtension, kind: kind, title: title, parentID: parentID)
            return PreparedImport(items: [item], failures: [])
        } catch {
            return PreparedImport(items: [], failures: [title], reasons: [importFailureReason(error)])
        }
    }

    /// Importação com tipo explícito para quem já conhece o formato do cartão.
    @discardableResult
    public func importText(
        _ text: String, as kind: ItemKind, into parentID: UUID? = nil, at anchor: BoardPoint? = nil
    ) -> BoardItem? {
        guard !isReadOnly else { return refuseEdit(nil) }
        guard let item = try? importer.importText(text, as: kind, parentID: parentID) else { return nil }
        let placed = insert(item, anchor: anchor)
        persist()
        return placed
    }

    // MARK: Cartões de texto

    /// Nota vazia, para ser escrita na página de leitura.
    /// Num mural só para ver (`isReadOnly`) devolve a nota sem pô-la no mural: as telas não chamam este método nesse caso.
    @discardableResult
    public func createNote(into parentID: UUID? = nil, anchor: BoardPoint? = nil) -> BoardItem {
        let note = BoardItem(kind: .text, title: "", parentID: parentID)
        guard !isReadOnly else { return refuseEdit(note) }
        let placed = insert(note, anchor: anchor)
        persist()
        return placed
    }

    /// Post-it vazio, para ser escrito na versão ampliada.
    /// Num mural só para ver (`isReadOnly`) devolve o post-it sem pô-lo no mural: as telas não chamam este método nesse caso.
    @discardableResult
    public func createSticky(
        into parentID: UUID? = nil, color: StickyColor = .yellow, at position: BoardPoint? = nil, anchor: BoardPoint? = nil
    ) -> BoardItem {
        // A pasta tem grade própria. No mural, um papel médio dá espaço para escrever sem mover os anteriores.
        let size = parentID == nil ? BoardLayout.newStickySize : nil
        let sticky = BoardItem(kind: .sticky, title: "", parentID: parentID, stickyColor: color, size: size)
        guard !isReadOnly else { return refuseEdit(sticky) }
        let placed = insert(sticky, anchor: anchor)
        if parentID != nil, let position {
            _ = board.placeInFolder(id: placed.id, at: position)
        }
        persist()
        return item(id: placed.id) ?? placed
    }

    // MARK: Lembretes

    /// Todos os cartões de lembrete do mural, de qualquer nível.
    public var reminderItems: [BoardItem] {
        let currentBoard = board
        if let reminderItemsCache { return reminderItemsCache }
        let reminders = currentBoard.items.filter { $0.kind == .reminder }
        reminderItemsCache = reminders
        return reminders
    }

    /// Cria um cartão para cada lembrete e grava uma vez ao final. O título do cartão é o do lembrete.
    @discardableResult
    public func addReminders(_ snapshots: [ReminderSnapshot], into parentID: UUID? = nil, anchor: BoardPoint? = nil) -> [BoardItem] {
        guard !isReadOnly else { return refuseEdit([]) }
        let now = Date.now
        var pending: [BoardItem] = []
        for (index, snapshot) in snapshots.enumerated() {
            pending.append(
                BoardItem(
                    kind: .reminder,
                    title: snapshot.title,
                    createdAt: now.addingTimeInterval(Double(index) * 0.001),
                    parentID: parentID,
                    reminder: snapshot))
        }
        let created = insertBatch(pending, anchor: anchor)
        if !created.isEmpty { persist() }
        return created
    }

    /// Troca o estado guardado do lembrete; o título do cartão acompanha.
    /// Num mural só para ver (`isReadOnly`) o lembrete fica como está, sem aviso: quem mantém o cartão é o Mac de quem o criou.
    /// - Returns: `false`, sem gravar, se o cartão não é um lembrete ou nada mudou.
    @discardableResult
    public func updateReminder(_ itemID: UUID, with snapshot: ReminderSnapshot) -> Bool {
        guard !isReadOnly else { return false }
        guard var item = item(id: itemID), item.kind == .reminder,
            item.reminder != snapshot || (item.reminder?.title != snapshot.title && item.title == item.reminder?.title)
        else { return false }
        let previousTitle = item.reminder?.title
        item.reminder = snapshot
        if item.title == previousTitle { item.title = snapshot.title }
        board.update(item)
        persist()
        return true
    }

    /// Marca o lembrete como apagado no Lembretes, mantendo o último estado conhecido.
    /// Num mural só para ver (`isReadOnly`) o lembrete fica como está, sem aviso.
    public func markReminderMissing(_ itemID: UUID) {
        guard !isReadOnly else { return }
        guard var item = item(id: itemID), item.kind == .reminder, var snapshot = item.reminder,
            !snapshot.isMissing
        else { return }
        snapshot.isMissing = true
        item.reminder = snapshot
        board.update(item)
        persist()
    }

    // MARK: Pastas

    /// Pasta vazia, solta no mural numa posição livre. Sem nome, vira "Nova pasta".
    /// Num mural só para ver (`isReadOnly`) devolve a pasta sem pô-la no mural: as telas não chamam este método nesse caso.
    @discardableResult
    public func createFolder(named name: String, anchor: BoardPoint? = nil) -> BoardItem {
        let folder = BoardItem(kind: .folder, title: Self.folderTitle(from: name))
        guard !isReadOnly else { return refuseEdit(folder) }
        let placed = insert(folder, anchor: anchor)
        persist()
        return placed
    }

    /// Pasta vazia dentro de outra pasta. Sem nome, vira "Nova pasta".
    /// - Returns: `nil`, sem criar nada, se o pai não é uma pasta ou já está no último nível (`Board.maximumFolderDepth`),
    ///   ou se o mural é só para ver (`isReadOnly`).
    @discardableResult
    public func createFolder(named name: String, into parentID: UUID) -> BoardItem? {
        guard !isReadOnly else { return refuseEdit(nil) }
        guard canCreateFolder(in: parentID) else { return nil }
        let placed = insert(BoardItem(kind: .folder, title: Self.folderTitle(from: name), parentID: parentID))
        persist()
        return placed
    }

    /// Renomeia uma pasta, sem espaços nas pontas.
    /// - Returns: `false`, sem mudar nada, se o item não é pasta, o nome fica vazio ou é igual ao atual.
    @discardableResult
    public func renameFolder(_ itemID: UUID, to name: String) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var item = item(id: itemID), item.kind == .folder else { return false }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != item.title else { return false }
        item.title = clean
        board.update(item)
        persist()
        return true
    }

    /// Renomeia qualquer cartão sem alterar seu conteúdo ou a legenda.
    /// - Returns: `false` se o cartão não existe, o nome fica vazio ou não mudou.
    @discardableResult
    public func renameItem(_ itemID: UUID, to name: String) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var item = item(id: itemID) else { return false }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // A marca de "título da pessoa" só é gravada em foto/vídeo (o título só aparece depois que a pessoa o dá) e em cartões
        // do Calendário e do Mapas (para distinguir um título escolhido pela pessoa do nome padrão do app; no Mapas, só o título da
        // pessoa aparece fora do mapa). Nos demais cartões, gravá-la mudaria os bytes sem efeito.
        let isMedia = item.kind == .image || item.kind == .video
        let isExplicitNoteFallback =
            item.kind == .text && ContentClassifier.shouldMarkExplicitNoteTitle(cleanTitle: clean, body: item.text)
        let marksTitle = isMedia || item.appLink?.app == .calendar || item.appLink?.app == .maps || isExplicitNoteFallback
        // Nome vazio tira a marca da pessoa apenas em foto e vídeo.
        if clean.isEmpty {
            guard isMedia, item.titleSetByUser else { return false }
            item.titleSetByUser = false
            // O nome do arquivo já foi trocado pelo título: tirá-lo deixa a mídia sem nome, para a busca não achar o texto que a
            // pessoa tirou.
            item.title = ""
        } else {
            guard clean != item.title || (marksTitle && !item.titleSetByUser) else { return false }
            item.title = clean
            if marksTitle {
                item.titleSetByUser = true
            } else if item.kind == .text {
                item.titleSetByUser = false
            }
        }
        board.update(item)
        persist()
        return true
    }

    /// Diz se cabe uma pasta nova no pai: `nil` é o mural, que sempre aceita; uma pasta aceita enquanto a nova
    /// não passar do último nível (`Board.maximumFolderDepth`).
    public func canCreateFolder(in parentID: UUID?) -> Bool {
        guard let parentID else { return true }
        guard item(id: parentID)?.kind == .folder else { return false }
        // A pasta nova ficaria um nível abaixo do pai, que já está um nível abaixo das pastas que o cercam.
        return board.depth(of: parentID) + 2 <= Board.maximumFolderDepth
    }

    /// Grava título e corpo (Markdown) de uma nota. Sem título, usa a primeira linha do corpo.
    /// Corpo novo descarta as frases curtas escolhidas para o anterior.
    public func updateNote(_ itemID: UUID, title: String, text: String) {
        guard !isReadOnly else { return refuseEdit() }
        guard var item = item(id: itemID), item.kind == .text else { return }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = cleanTitle.isEmpty ? (body.map { ContentClassifier.title(forText: $0) } ?? "") : cleanTitle
        let explicitTitle = ContentClassifier.shouldMarkExplicitNoteTitle(cleanTitle: cleanTitle, body: body)
        let textChanged = item.title != resolvedTitle || item.text != body || item.titleSetByUser != explicitTitle
        if item.text != body { item.keySentences = nil }
        item.title = resolvedTitle
        item.text = body
        item.titleSetByUser = explicitTitle
        // Reconcilia anexos mesmo quando título e corpo voltam ao estado original (ex.: imagem colada e desfeita antes de concluir).
        let previousAttachments = item.attachments
        let dropped = reconcileAttachments(of: &item)
        guard textChanged || item.attachments != previousAttachments || !dropped.isEmpty else { return }
        board.update(item)
        releaseFiles(named: dropped, saved: persist())
    }

    /// Reconcilia os anexos de uma nota já gravada com as referências atuais do texto, liberando arquivos órfãos.
    /// - Returns: `true` se a lista de anexos mudou ou liberou arquivos.
    @discardableResult
    public func reconcileNoteAttachments(for itemID: UUID) -> Bool {
        guard !isReadOnly else { return false }
        guard var item = item(id: itemID), item.kind == .text else { return false }
        let previousAttachments = item.attachments
        let dropped = reconcileAttachments(of: &item)
        guard item.attachments != previousAttachments || !dropped.isEmpty else { return false }
        board.update(item)
        releaseFiles(named: dropped, saved: persist())
        return true
    }

    /// Marca ou desmarca a tarefa do bloco `segment` da nota. `source` é o texto que a página mostrava:
    /// se a nota mudou desde então, nada muda. As frases curtas guardadas continuam valendo, porque só a caixa muda.
    /// - Returns: `false`, sem alterar nada, se o cartão não é uma nota, o texto não é mais `source` ou o bloco não é tarefa.
    @discardableResult
    public func toggleNoteTask(_ itemID: UUID, segment: Int, in source: String) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var item = item(id: itemID), item.kind == .text, item.text == source,
            let toggled = TextSegmenter.segment(source).togglingTask(inSegment: segment)
        else { return false }
        if let record = item.keySentences, record.matches(source) {
            item.keySentences = record.rehashed(for: toggled)
        }
        item.text = toggled
        board.update(item)
        persist()
        return true
    }

    /// Liga uma imagem já gravada à nota e grava o mural: o arquivo fica citado na hora, então
    /// uma queda antes de a nota ser concluída não deixa arquivo órfão.
    /// - Returns: `false`, sem alterar nada, se o cartão não existe ou não é uma nota.
    @discardableResult
    public func addNoteAttachment(_ attachment: NoteAttachment, to itemID: UUID) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var item = item(id: itemID), item.kind == .text else { return false }
        var attachments = item.attachments ?? []
        guard !attachments.contains(where: { $0.fileName == attachment.fileName }) else { return true }
        attachments.append(attachment)
        item.attachments = attachments
        board.update(item)
        persist()
        return true
    }

    /// Apaga o arquivo de uma imagem preparada que não entrou na nota, se nenhum cartão o cita.
    public func discardNoteImage(_ attachment: NoteAttachment) {
        guard !isPersistenceSuspended, !citedFileNames(in: board).contains(attachment.fileName) else { return }
        importer.removeFile(named: attachment.fileName)
    }

    /// Grava texto e cor de um post-it. O título acompanha a primeira linha.
    public func updateSticky(_ itemID: UUID, text: String, color: StickyColor) {
        guard !isReadOnly else { return refuseEdit() }
        guard var item = item(id: itemID), item.kind == .sticky else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = trimmed.isEmpty ? nil : trimmed
        guard item.text != body || item.stickyColor != color else { return }
        item.text = body
        item.title = body.map { ContentClassifier.title(forText: $0) } ?? ""
        item.stickyColor = color
        board.update(item)
        persist()
    }

    /// Define a cor do cartão (`nil` tira a cor). Vale para qualquer tipo de cartão.
    /// - Returns: `false`, sem alterar nada, se o cartão não existe ou já tem essa cor.
    @discardableResult
    public func setColorTag(_ color: TagColor?, for itemID: UUID) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var item = item(id: itemID), item.colorTag != color else { return false }
        item.colorTag = color
        board.update(item)
        persist()
        return true
    }

    /// Define as etiquetas com nome do cartão, normalizadas por `TagName.normalize`; a lista vazia tira todas. Vale para qualquer
    /// tipo de cartão, inclusive pastas.
    /// - Returns: `false`, sem alterar nada, se o cartão não existe ou já tem essas etiquetas depois de normalizadas.
    @discardableResult
    public func setTags(_ tags: [String], for itemID: UUID) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        let tags = TagName.normalize(tags)
        guard var item = item(id: itemID), item.tags != tags else { return false }
        item.tags = tags
        board.update(item)
        persist()
        return true
    }

    /// Define os destaques de texto do cartão de PDF, normalizados por `PDFHighlight.normalize`; a lista vazia tira todos.
    /// - Returns: `false`, sem alterar nada, se o cartão não existe, não é um PDF ou já tem esses destaques depois de normalizados.
    @discardableResult
    public func setHighlights(_ highlights: [PDFHighlight], for itemID: UUID) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        let highlights = PDFHighlight.normalize(highlights)
        guard var item = item(id: itemID), item.kind == .pdf, item.highlights != highlights else { return false }
        item.highlights = highlights
        board.update(item)
        persist()
        return true
    }

    /// Guarda as frases curtas escolhidas, se ainda valem para o texto atual do cartão
    /// (ele pode ter mudado enquanto o modelo escolhia). Vale também num mural só para ver (`isReadOnly`): as frases curtas
    /// são de cada Mac e não vão para as outras pessoas.
    @discardableResult
    public func setKeySentences(_ record: KeySentenceRecord, for itemID: UUID) -> Bool {
        guard var item = item(id: itemID), let source = NoteFolding.source(of: item), record.matches(source) else {
            return false
        }
        guard item.keySentences != record else { return true }
        item.keySentences = record
        board.update(item)
        persist()
        return true
    }

    // MARK: Alterações

    /// Cria um texto livre diretamente no mural, numa posição livre (perto da âncora, quando há uma).
    /// Num mural só para ver (`isReadOnly`) devolve o texto sem pô-lo no mural: as telas não chamam este método nesse caso.
    @discardableResult
    public func createFreeText(_ text: String = "", at position: BoardPoint? = nil, anchor: BoardPoint? = nil) -> BoardFreeText {
        // Com âncora, o texto nasce centrado nela; se o lugar está ocupado, na vaga mais perto em volta (`freeTextPosition`).
        let position = BoardLayout.clamped(
            position
                ?? BoardLayout.freeTextPosition(
                    avoiding: board.rootItems, freeTexts: board.freeTexts, anchor: anchor, within: anchor.flatMap { _ in visibleArea?() })
        )
        let freeText = BoardFreeText(text: text, position: position)
        guard !isReadOnly else { return refuseEdit(freeText) }
        board.add(freeText)
        persist()
        return freeText
    }

    /// Atualiza o conteúdo de um texto livre, aplicando o limite de caracteres do domínio.
    /// - Returns: `false` quando o texto não existe ou já tinha o mesmo conteúdo normalizado.
    @discardableResult
    public func updateFreeText(_ freeTextID: UUID, text: String) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var freeText = freeText(id: freeTextID) else { return false }
        let normalized = BoardFreeText.normalized(text)
        guard freeText.text != normalized else { return false }
        freeText.text = normalized
        board.update(freeText)
        persist()
        return true
    }

    /// Move um texto livre e mantém o ponto dentro do mural.
    @discardableResult
    public func moveFreeText(_ freeTextID: UUID, to position: BoardPoint) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard let current = freeText(id: freeTextID), current.position != BoardLayout.clamped(position) else {
            return false
        }
        board.moveFreeText(id: freeTextID, to: position)
        persist()
        return true
    }

    /// Muda o tamanho de um texto livre (regras em `Board.resizeFreeText`): `nil`, ou o tamanho padrão, devolve o quadrado padrão.
    /// - Returns: `false` quando o texto não existe ou já tinha esse tamanho.
    @discardableResult
    public func resizeFreeText(_ freeTextID: UUID, to size: BoardSize?) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard board.resizeFreeText(id: freeTextID, to: size) else { return false }
        persist()
        return true
    }

    /// Muda o alinhamento das linhas de um texto livre.
    /// - Returns: `false` quando o texto não existe ou já tinha esse alinhamento.
    @discardableResult
    public func setFreeTextAlignment(_ freeTextID: UUID, to alignment: BoardFreeText.Alignment) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard board.setFreeTextAlignment(id: freeTextID, to: alignment) else { return false }
        persist()
        return true
    }

    /// Muda posição e tamanho de um texto livre numa só gravação (arrastar um canto que não é o de baixo à direita).
    /// - Returns: `false` quando o texto não existe ou já estava assim.
    @discardableResult
    public func resizeFreeText(_ freeTextID: UUID, to size: BoardSize?, at origin: BoardPoint) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard board.setFreeTextFrame(id: freeTextID, origin: origin, size: size) else { return false }
        persist()
        return true
    }

    /// Apaga um texto livre sem tocar nos arquivos dos cartões.
    @discardableResult
    public func deleteFreeText(_ freeTextID: UUID) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard !isPersistenceSuspended else {
            lastError = String(
                localized: "Não foi possível apagar o texto livre: a persistência está suspensa.", bundle: #bundle,
                comment:
                    "Aviso: a gravação do mural está suspensa e por isso o texto solto não foi apagado. «Texto livre» é um texto posto direto no mural, fora de cartões."
            )
            return false
        }
        var candidate = board
        guard candidate.removeFreeText(id: freeTextID) else { return false }
        guard persistence == .deferred else {
            do {
                try store.save(candidate)
            } catch {
                lastError =
                    switch ErrorMessage.specificMessage(for: error) {
                    case let reason?:
                        String(
                            localized: "Não foi possível apagar o texto livre: \(reason)", bundle: #bundle,
                            comment: "Aviso ao apagar um texto solto do mural. O valor é o motivo, uma frase completa já traduzida.")
                    case nil:
                        String(
                            localized: "Não foi possível apagar o texto livre.", bundle: #bundle,
                            comment: "Aviso ao apagar um texto solto do mural, sem motivo específico.")
                    }
                return false
            }
            board = candidate
            return true
        }
        board = candidate
        return true
    }

    public func toggleChecklistEntry(_ entryID: UUID, in itemID: UUID) {
        guard !isReadOnly else { return refuseEdit() }
        guard var item = item(id: itemID), item.checklist != nil else { return }
        item.checklist?.toggle(entryID: entryID)
        board.update(item)
        persist()
    }

    public func setCaption(_ text: String, for itemID: UUID) {
        guard !isReadOnly else { return refuseEdit() }
        guard var item = item(id: itemID) else { return }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let caption = clean.isEmpty ? nil : clean
        guard item.caption != caption else { return }
        item.caption = caption
        board.update(item)
        persist()
    }

    /// Muda a posição de um cartão solto (arredondada e nunca antes de `BoardLayout.minimumCoordinate`) e o leva para cima dos outros.
    public func move(_ itemID: UUID, to position: BoardPoint) {
        guard !isReadOnly else { return refuseEdit() }
        guard board.move(id: itemID, to: BoardLayout.clamped(position)) else { return }
        persist()
    }

    /// Muda o tamanho de um cartão solto (regras em `Board.resize`: post-it, foto, tabela e evento do Calendário): `nil`, ou o tamanho padrão, devolve
    /// o cartão ao padrão. Não muda a posição nem leva o cartão para cima dos outros.
    /// - Returns: `false` quando o cartão não existe, não muda de tamanho ou já tinha esse tamanho.
    @discardableResult
    public func resize(_ itemID: UUID, to size: BoardSize?) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard board.resize(id: itemID, to: size) else { return false }
        persist()
        return true
    }

    /// Muda posição e tamanho de um cartão solto numa só gravação (arrastar um canto que não é o de baixo à direita), sem levar o
    /// cartão para cima dos outros (regras em `Board.setFrame`).
    /// - Returns: `false` quando o cartão não existe, não muda de tamanho, está numa pasta ou já estava assim.
    @discardableResult
    public func resize(_ itemID: UUID, to size: BoardSize?, at origin: BoardPoint) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard board.setFrame(id: itemID, origin: origin, size: size) else { return false }
        persist()
        return true
    }

    /// Põe o post-it num lugar livre da pasta onde ele está, por cima dos outros (regras em `Board.placeInFolder`).
    public func placeInFolder(_ itemID: UUID, at position: BoardPoint) {
        guard !isReadOnly else { return refuseEdit() }
        guard board.placeInFolder(id: itemID, at: position) else { return }
        persist()
    }

    /// Muda a posição de vários cartões soltos de uma vez (organizar), sem mexer em quem fica por cima.
    /// - Returns: onde estavam os cartões que mudaram de lugar, para desfazer.
    @discardableResult
    public func arrange(_ positions: [UUID: BoardPoint]) -> [UUID: BoardPoint] {
        guard !isReadOnly else { return refuseEdit([:]) }
        // Ids repetidos (mural lido de arquivo ou do iCloud) não derrubam o app: vale o primeiro cartão de cada id.
        // A posição vem da primeira cópia de cada id ANTES de filtrar pelo pedido: se ela já está no destino, o id não entra e a
        // segunda cópia (que não se move) não empresta o lugar dela ao desfazer.
        let firstPositions = Dictionary(board.rootItems.map { ($0.id, $0.position) }, uniquingKeysWith: { first, _ in first })
        let previous = firstPositions.filter { id, position in positions[id].map { $0 != position } ?? false }
        guard board.setPositions(positions) > 0 else { return [:] }
        persist()
        return previous
    }

    /// Guarda um cartão, ou uma pasta com tudo que há nela, dentro de outra pasta (regras em `Board.moveIntoFolder`).
    public func moveIntoFolder(_ itemID: UUID, folderID: UUID) {
        guard !isReadOnly else { return refuseEdit() }
        guard board.moveIntoFolder(id: itemID, folderID: folderID) else { return }
        persist()
    }

    /// Guarda todos os cartões juntos, ou não altera o mural se qualquer um deixou de ser válido.
    @discardableResult
    public func moveGroupIntoFolder(_ origins: [UUID: BoardPoint], folderID: UUID) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard !origins.isEmpty,
            origins.allSatisfy({ id, position in
                board.item(id: id)?.parentID == nil && board.item(id: id)?.position == position
            })
        else { return false }
        var candidate = board
        for id in origins.keys {
            guard candidate.moveIntoFolder(id: id, folderID: folderID) else { return false }
        }
        board = candidate
        persist()
        return true
    }

    /// Tira o cartão de dentro da pasta e o solta no mural, numa posição livre (a mesma regra de colar).
    public func moveToBoard(_ itemID: UUID) {
        guard !isReadOnly else { return refuseEdit() }
        guard let item = item(id: itemID), item.parentID != nil else { return }
        // A vaga é do tamanho que o cartão tem: um post-it redimensionado guarda o tamanho dentro da pasta.
        let position = BoardLayout.importPositions(
            sizes: [BoardLayout.size(of: item)], anchor: nil, avoiding: board.rootItems, alsoAvoiding: board.looseObstacles)[0]
        guard board.moveToBoard(id: itemID, at: position) else { return }
        persist()
    }

    /// Sobe o cartão um nível: da pasta para a pasta que a guarda ou, se a pasta está solta, para o mural.
    /// Um cartão que já está solto fica como está.
    public func moveUp(_ itemID: UUID) {
        guard !isReadOnly else { return refuseEdit() }
        guard let parentID = item(id: itemID)?.parentID else { return }
        if let grandparentID = item(id: parentID)?.parentID {
            moveIntoFolder(itemID, folderID: grandparentID)
        } else {
            moveToBoard(itemID)
        }
    }

    /// Quantos cartões há dentro da pasta, em qualquer nível. As subpastas contam como cartões.
    public func descendantCount(of folderID: UUID) -> Int {
        let currentBoard = board
        guard item(id: folderID)?.kind == .folder else { return 0 }
        return currentBoard.descendantCount(
            of: folderID,
            byParent: folderChildrenByParent(for: currentBoard))
    }

    /// Apaga o cartão (e, se for pasta, tudo que há dentro dela, em qualquer nível) junto com os arquivos guardados.
    public func delete(_ itemID: UUID) {
        guard !isReadOnly else { return refuseEdit() }
        guard !isPersistenceSuspended else {
            lastError = String(
                localized: "Não foi possível apagar o item: a persistência está suspensa. Nenhum arquivo foi removido.", bundle: #bundle,
                comment: "Aviso: a gravação do mural está suspensa e por isso o cartão não foi apagado. «Item» é um cartão ou uma pasta.")
            return
        }

        var candidate = board
        let removed = candidate.remove(id: itemID)
        guard !removed.isEmpty else { return }
        var names = Set<String>()
        for item in removed {
            names.formUnion(item.assetFileNames)
        }
        if persistence == .deferred {
            board = candidate
            deferredDeletions.formUnion(names)
            return
        }
        do {
            // O mural precisa estar gravado antes de publicar a remoção em memória
            // ou apagar os arquivos que ele ainda referencia.
            try store.save(candidate)
        } catch {
            lastError =
                switch ErrorMessage.specificMessage(for: error) {
                case let reason?:
                    String(
                        localized: "Não foi possível apagar o item. \(reason) Nenhum arquivo foi removido.", bundle: #bundle,
                        comment: "Aviso ao apagar um cartão ou pasta. O valor é o motivo, uma frase completa já traduzida.")
                case nil:
                    String(
                        localized: "Não foi possível apagar o item. Nenhum arquivo foi removido.", bundle: #bundle,
                        comment: "Aviso ao apagar um cartão ou pasta, sem motivo específico.")
                }
            return
        }

        board = candidate
        let cited = citedFileNames(in: candidate)
        for name in names where !cited.contains(name) {
            importer.removeFile(named: name)
        }
    }

    /// Finaliza a remoção de arquivos somente depois de a sessão ter publicado
    /// com sucesso o snapshot transacional do novo board.
    public func finalizeDeferredDeletions() {
        finalizeDeferredDeletions(persistedBoard: board)
    }

    /// Apaga só os arquivos que a versão gravada (`persistedBoard`) já não cita em nenhum cartão.
    /// Uma exclusão feita enquanto a gravação acontecia continua adiada até a próxima,
    /// para que o disco nunca tenha um board apontando para um arquivo já apagado.
    /// Um nome que o mural atual voltou a citar sai da fila sem ser apagado. Um nome segurado (`holdFiles`) espera na fila.
    public func finalizeDeferredDeletions(persistedBoard: Board) {
        guard persistence == .deferred, !deferredDeletions.isEmpty else { return }
        let persisted = citedFileNames(in: persistedBoard)
        let current = citedFileNames(in: board)
        var pending = Set<String>()
        for name in deferredDeletions {
            if current.contains(name) { continue }
            if persisted.contains(name) || heldFileNames.contains(name) {
                pending.insert(name)
            } else {
                importer.removeFile(named: name)
            }
        }
        deferredDeletions = pending
    }

    /// Passa a segurar no disco exatamente estes arquivos, os que um desfazer (ou refazer) ainda pode devolver ao mural: sem isso,
    /// a gravação seguinte a apagar um cartão levaria o arquivo, e desfazer devolveria um cartão sem a imagem ou o PDF.
    ///
    /// Troca o conjunto inteiro: quem chama (a sessão) sabe quais entradas do desfazer ainda existem e manda só os arquivos delas.
    /// Um nome que sai do conjunto e já está na fila de remoção é apagado na próxima finalização, se nem a versão gravada nem o
    /// mural atual o citam. Só a remoção adiada (`finalizeDeferredDeletions(persistedBoard:)`) respeita a retenção, então o
    /// desfazer de cartões com arquivo exige `persistence: .deferred`; no modo imediato, apagar remove o arquivo na hora. O arquivo
    /// segurado continua fora do mural gravado: exportação e iCloud não o veem (o espelho do iCloud Drive copia `Items/` inteira).
    public func setHeldFiles(_ names: Set<String>) {
        heldFileNames = names
    }

    /// Solta todos os arquivos segurados (a sessão fechou e o histórico de desfazer acabou). Os que nenhum cartão cita saem na
    /// próxima finalização.
    public func releaseHeldFiles() {
        heldFileNames.removeAll()
    }

    /// Troca o mural pelo resultado de uma junção com o que chegou do iCloud (`BoardMerge.apply`).
    ///
    /// Vale também num mural só para ver (`isReadOnly`): é assim que quem só vê recebe o que as outras pessoas mudaram, e a junção
    /// não é uma ação da pessoa. Os arquivos que o mural deixou de citar entram na mesma fila de remoção adiada de `delete`: nada é
    /// apagado antes de a versão nova estar gravada (`finalizeDeferredDeletions(persistedBoard:)`). Quem chama avisa a gravação
    /// como depois de um `delete`; no modo imediato o mural é gravado antes de a troca valer e só então os arquivos saem.
    /// - Returns: `false`, sem trocar nada, se a persistência está suspensa ou a gravação imediata falha (`lastError` explica).
    @discardableResult
    public func applyMergedBoard(_ merged: Board) -> Bool {
        guard merged != board else { return true }
        guard !isPersistenceSuspended else {
            lastError = String(
                localized: "Não foi possível aplicar o que chegou do iCloud: a persistência está suspensa. Nenhum arquivo foi removido.",
                bundle: #bundle,
                comment: "Aviso: a gravação do mural está suspensa e por isso as mudanças vindas do iCloud não foram aplicadas.")
            return false
        }

        let released = citedFileNames(in: board).subtracting(citedFileNames(in: merged))
        if persistence == .deferred {
            board = merged
            deferredDeletions.formUnion(released)
            return true
        }
        do {
            // Como em `delete`: o mural novo precisa estar gravado antes de valer em memória ou de apagar arquivos.
            try store.save(merged)
        } catch {
            lastError =
                switch ErrorMessage.specificMessage(for: error) {
                case let reason?:
                    String(
                        localized: "Não foi possível aplicar o que chegou do iCloud. \(reason) Nenhum arquivo foi removido.",
                        bundle: #bundle,
                        comment: "Aviso ao receber mudanças do iCloud. O valor é o motivo, uma frase completa já traduzida.")
                case nil:
                    String(
                        localized: "Não foi possível aplicar o que chegou do iCloud. Nenhum arquivo foi removido.", bundle: #bundle,
                        comment: "Aviso ao receber mudanças do iCloud, sem motivo específico.")
                }
            return false
        }
        board = merged
        for name in released { importer.removeFile(named: name) }
        return true
    }

    // MARK: Interno

    private static func folderTitle(from name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty
            ? String(
                localized: "Nova pasta", bundle: #bundle,
                comment: "Nome padrão de uma pasta de cartões criada no mural sem título.")
            : trimmed
    }

    /// O aviso de `lastError` quando uma ação da pessoa é recusada num mural só para ver.
    static var readOnlyMessage: String {
        String(
            localized: "Este mural é só para ver: quem compartilhou não deu permissão para editar.", bundle: #bundle,
            comment: "Aviso ao tentar editar um mural compartilhado só para leitura. «mural» é o quadro de cartões do app.")
    }

    /// Recusa uma ação da pessoa num mural só para ver: avisa em `lastError` e devolve o valor de "nada feito" do método.
    func refuseEdit<Value>(_ nothingDone: Value) -> Value {
        lastError = Self.readOnlyMessage
        return nothingDone
    }

    /// O mesmo para os métodos que não devolvem nada.
    func refuseEdit() {
        lastError = Self.readOnlyMessage
    }

    /// Cartões soltos no mural ganham uma posição livre; os de pasta não precisam.
    func insert(_ item: BoardItem, anchor: BoardPoint? = nil) -> BoardItem {
        insertBatch([item], anchor: anchor)[0]
    }

    /// Insere um lote calculando as vagas livres uma única vez contra o snapshot atual dos cartões raiz.
    /// Itens que já pertencem a uma pasta não participam do posicionamento do mural.
    ///
    /// Cartão cujo pai deixou de ser uma pasta válida (apagada em outro Mac enquanto a folha estava aberta, por exemplo) entra
    /// solto no mural: um cartão sem pai é invisível e a validação do pacote recusa o mural inteiro por causa dele. A regra mora
    /// aqui, no funil, para valer para todo chamador, e o lote continua sendo uma única entrada de desfazer.
    func insertBatch(_ items: [BoardItem], anchor: BoardPoint? = nil) -> [BoardItem] {
        guard !items.isEmpty else { return [] }
        var placed = items
        // Livros novos começam em Grande. Alterar o tamanho Normal também ampliaria capas em murais antigos.
        for index in placed.indices where placed[index].size == nil {
            let item = placed[index]
            if item.kind == .book || (item.kind == .appLink && item.appLink?.app == .books) {
                placed[index].size = BoardLayout.size(of: .large, for: item)
            }
        }
        if placed.contains(where: { $0.parentID != nil }) {
            // `uniquingKeysWith`: o mural lido de arquivo ou do iCloud pode trazer ids repetidos e `uniqueKeysWithValues` cai com eles.
            var byID = Dictionary((board.items + placed).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            // Pais antes dos filhos (menos pais acima, no mural e no lote): a pasta que vai solta leva o conteúdo junto, então o
            // filho só é conferido depois de `byID` já mostrar o pai solto. O teto evita laço num ciclo de dado corrompido.
            func parentsAbove(_ item: BoardItem) -> Int {
                var count = 0
                var next = item.parentID
                while count <= Board.maximumFolderDepth, let id = next, let parent = byID[id] {
                    count += 1
                    next = parent.parentID
                }
                return count
            }
            let withParent = placed.indices.filter { placed[$0].parentID != nil }.sorted {
                parentsAbove(placed[$0]) < parentsAbove(placed[$1])
            }
            for index in withParent where !Board.hasValidParentChain(placed[index], in: byID) {
                placed[index].parentID = nil
                placed[index].folderPosition = nil
                byID[placed[index].id] = placed[index]
            }
        }
        let rootIndices = placed.indices.filter { placed[$0].parentID == nil }
        if !rootIndices.isEmpty {
            let positions = BoardLayout.importPositions(
                sizes: rootIndices.map { BoardLayout.size(of: placed[$0]) }, anchor: anchor, avoiding: board.rootItems,
                alsoAvoiding: board.looseObstacles, within: anchor.flatMap { _ in visibleArea?() })
            for (index, position) in zip(rootIndices, positions) {
                placed[index].position = position
            }
        }
        var updatedBoard = board
        updatedBoard.items.append(contentsOf: placed)
        updatedBoard.formatVersion = updatedBoard.requiredFormatVersion
        board = updatedBoard
        return placed
    }

    @discardableResult
    func persist() -> Bool {
        guard persistence == .immediate, !isPersistenceSuspended else { return false }
        do {
            try store.save(board)
            return true
        } catch {
            lastError =
                switch ErrorMessage.specificMessage(for: error) {
                case let reason?:
                    String(
                        localized: "Não foi possível salvar o mural: \(reason)", bundle: #bundle,
                        comment:
                            "Aviso ao gravar um mural. O valor é o motivo, uma frase completa já traduzida. «mural» é o quadro de cartões do app."
                    )
                case nil:
                    String(
                        localized: "Não foi possível salvar o mural.", bundle: #bundle,
                        comment: "Aviso ao gravar um mural, sem motivo específico. «mural» é o quadro de cartões do app.")
                }
            return false
        }
    }

    /// Nomes de arquivo citados por algum cartão do mural.
    func citedFileNames(in board: Board) -> Set<String> {
        var names = Set<String>()
        for item in board.items {
            names.formUnion(item.assetFileNames)
        }
        return names
    }

    /// Ajusta os anexos da nota ao texto: fica quem o texto cita, e um nome citado cujo arquivo existe entra
    /// com o tamanho lido do arquivo. Um cartão embutido fica enquanto o texto cita o id dele; não tem arquivo, então nunca é
    /// lido do disco nem sai na lista de arquivos removidos.
    /// - Returns: os nomes de arquivo que deixaram de ser anexos da nota.
    private func reconcileAttachments(of item: inout BoardItem) -> [String] {
        let (referenced, cardIDs) = NoteImageMarkup.references(in: item.text ?? "")
        let referencedNames = Set(referenced)
        let referencedCards = Set(cardIDs)
        let old = item.attachments ?? []
        var firstNames = Set<String>()
        var kept = old.filter { attachment in
            // Cartões embutidos: só o primeiro de cada nome fica. As imagens mantêm o comportamento de sempre.
            if attachment.isCard {
                guard firstNames.insert(attachment.fileName).inserted else { return false }
                return attachment.cardID.map(referencedCards.contains) ?? false
            }
            return referencedNames.contains(attachment.fileName)
        }
        var keptNames = Set<String>()
        keptNames.reserveCapacity(kept.count + referenced.count)
        for attachment in kept { keptNames.insert(attachment.fileName) }
        for name in referenced where !keptNames.contains(name) {
            let url = importer.itemsDirectory.appendingPathComponent(name)
            guard let metadata = ImageInspector.inspect(url) else { continue }
            kept.append(NoteAttachment(fileName: name, pixelWidth: metadata.pixelWidth, pixelHeight: metadata.pixelHeight))
            keptNames.insert(name)
        }
        item.attachments = kept.isEmpty ? nil : kept
        var removed: [String] = []
        removed.reserveCapacity(old.count)
        for attachment in old where !attachment.isCard && !keptNames.contains(attachment.fileName) {
            removed.append(attachment.fileName)
        }
        return removed
    }

    /// Manda para a remoção os arquivos que saíram de uma nota: no modo imediato, apaga os que o mural
    /// gravado já não cita; no adiado, espera a gravação da sessão.
    func releaseFiles(named names: [String], saved: Bool) {
        guard !names.isEmpty else { return }
        if persistence == .deferred {
            deferredDeletions.formUnion(names)
        } else if saved {
            let cited = citedFileNames(in: board)
            for name in names where !cited.contains(name) { importer.removeFile(named: name) }
        }
    }
}
