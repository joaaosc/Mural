import Foundation

/// O que chegou do iCloud para um mural: cartões, textos livres e ligações entre cartões gravados ou apagados por outro Mac (os
/// cartões na forma de `SharedFieldPolicy.shared`) e a ordem de empilhamento conhecida de cada cartão.
public struct RemoteBoardChanges: Equatable, Sendable {
    /// Cartões criados ou alterados por outro Mac, inteiros.
    public var savedItems: [BoardItem]
    /// Cartões apagados por outro Mac. Apagar uma pasta lista também tudo que havia dentro dela.
    public var deletedItemIDs: Set<UUID>
    public var savedFreeTexts: [BoardFreeText]
    public var deletedFreeTextIDs: Set<UUID>
    /// Ligações criadas ou alteradas por outro Mac, inteiras.
    public var savedConnectors: [BoardConnector]
    /// Ligações apagadas em outro Mac. Quem apaga um cartão apaga também as ligações dele, e cada uma vem listada aqui.
    public var deletedConnectorIDs: Set<UUID>
    public var savedDiagrams: [BoardDiagram]
    public var deletedDiagramIDs: Set<UUID>
    /// O número de empilhamento de cada cartão (`StackingOrder`). Quem não tem número fica no fim da lista.
    public var layers: [UUID: Double]

    public init(
        savedItems: [BoardItem] = [],
        deletedItemIDs: Set<UUID> = [],
        savedFreeTexts: [BoardFreeText] = [],
        deletedFreeTextIDs: Set<UUID> = [],
        savedConnectors: [BoardConnector] = [],
        deletedConnectorIDs: Set<UUID> = [],
        savedDiagrams: [BoardDiagram] = [],
        deletedDiagramIDs: Set<UUID> = [],
        layers: [UUID: Double] = [:]
    ) {
        self.savedItems = savedItems
        self.deletedItemIDs = deletedItemIDs
        self.savedFreeTexts = savedFreeTexts
        self.deletedFreeTextIDs = deletedFreeTextIDs
        self.savedConnectors = savedConnectors
        self.deletedConnectorIDs = deletedConnectorIDs
        self.savedDiagrams = savedDiagrams
        self.deletedDiagramIDs = deletedDiagramIDs
        self.layers = layers
    }
}

/// O mural depois de juntar o que chegou do iCloud com o que a pessoa fez neste Mac.
public struct BoardMergeResult: Equatable, Sendable {
    public var board: Board
    /// Cada cópia de conflito criada, com o id do cartão original, para a pessoa saber onde foi parar o que ela escreveu.
    public var conflictCopies: [UUID: UUID]
    /// Os cartões que o conserto da estrutura levou ao mural (`Board.repairStructure`), na ordem em que ganharam posição.
    public var repairedItemIDs: [UUID]

    public init(board: Board, conflictCopies: [UUID: UUID] = [:], repairedItemIDs: [UUID] = []) {
        self.board = board
        self.conflictCopies = conflictCopies
        self.repairedItemIDs = repairedItemIDs
    }
}

/// Junta o que outro Mac fez no mural com o que a pessoa fez neste Mac antes de ver as mudanças delas.
///
/// Dois Macs mexendo no mesmo cartão ao mesmo tempo é o caso comum, não a exceção, e nenhuma das duas pessoas deve perder o que
/// escreveu. Por isso a junção é campo a campo, e o que não dá para juntar (o mesmo trecho do texto, ou a mesma linha de uma lista)
/// fica numa cópia de conflito ao lado do cartão, em vez de um dos lados vencer em silêncio.
public enum BoardMerge {
    /// Quanto uma cópia de conflito se afasta do original, para não ficar escondida embaixo dele.
    private static let copyOffset = 24.0

    // MARK: Um cartão

    /// Junta as duas versões de um cartão que mudou nos dois lados, campo a campo, tendo como referência a `base`: o cartão como o
    /// iCloud o conhecia antes.
    ///
    /// - Campo que o local não mudou, vale o do remote; que o remote não mudou, o do local; mudado para o mesmo valor, ele.
    /// - Mudado dos dois jeitos, o texto passa pela `TextMerge`, a lista pela `ChecklistMerge` e os anexos se somam pelo nome do
    ///   arquivo (primeiro os do remote), e os destaques de PDF se juntam um a um pelo `id` (`PDFHighlight.merge`), sem conflito. Os outros campos ficam como no local, a última mudança a chegar ao iCloud.
    /// - Se o texto, a lista, as células de uma tabela ou as contas de uma função colidem, o cartão fica com a versão do remote e o que o local escreveu vira uma cópia de conflito.
    /// - O título de um post-it acompanha o texto final sempre que o texto passa pela junção (juntado ou em colisão), como ao editar o
    ///   post-it; o de uma nota ou lista segue a regra dos campos.
    /// - Sem `base` (o cartão é novo para o iCloud), vale o local em tudo, sem cópia.
    ///
    /// Os cartões são comparados na forma `SharedFieldPolicy.shared`, e o resultado guarda as partes locais do cartão local.
    /// - Returns: o cartão junto e, se algo colidiu, a cópia de conflito com o conteúdo do local.
    public static func mergeItem(
        base: BoardItem?, local: BoardItem, remote: BoardItem, now: Date = .now
    ) -> (merged: BoardItem, conflictCopy: BoardItem?) {
        let mine = SharedFieldPolicy.shared(local)
        guard let base else { return (SharedFieldPolicy.preservingLocalFields(of: local, in: mine), nil) }

        let original = SharedFieldPolicy.shared(base)
        let theirs = SharedFieldPolicy.shared(remote)
        let changedHere = mine.changedFields(from: original)
        let changedThere = theirs.changedFields(from: original)
        let differing = mine.changedFields(from: theirs)

        // O que o local não mudou já vale o do remote, então a junção parte dele.
        var merged = theirs
        merged.id = local.id
        var collided = false
        var textWasMerged = false
        for field in BoardItem.Field.allCases where SharedFieldPolicy.scope(of: field) == .shared && changedHere.contains(field) {
            guard changedThere.contains(field), differing.contains(field) else {
                // Só o local mudou, ou os dois mudaram para o mesmo valor.
                assign(field, from: mine, to: &merged)
                continue
            }
            switch field {
            case .text:
                textWasMerged = true
                if let text = TextMerge.merge(base: original.text ?? "", local: mine.text ?? "", remote: theirs.text ?? "") {
                    merged.text = text.isEmpty ? nil : text
                } else {
                    collided = true
                }
            case .checklist:
                if let baseList = original.checklist, let localList = mine.checklist, let remoteList = theirs.checklist,
                    let list = ChecklistMerge.merge(base: baseList, local: localList, remote: remoteList)
                {
                    merged.checklist = list
                } else {
                    collided = true
                }
            case .highlights:
                merged.highlights = PDFHighlight.merge(base: original.highlights, local: mine.highlights, remote: theirs.highlights)
            case .attachments:
                var seen = Set<String>()
                let union = ((theirs.attachments ?? []) + (mine.attachments ?? [])).filter { seen.insert($0.fileName).inserted }
                merged.attachments = union.isEmpty ? nil : union
            // Uma tabela não se junta por dentro quando células ou escolhas científicas (tendência/função) colidem.
            case .table:
                if let mergedTable = mergeTable(base: original.table, local: mine.table, remote: theirs.table) {
                    merged.table = mergedTable
                } else {
                    collided = true
                }
            case .plot:
                if let mergedPlot = mergePlot(base: original.plot, local: mine.plot, remote: theirs.plot) {
                    merged.plot = mergedPlot
                } else {
                    collided = true
                }
            default:
                assign(field, from: mine, to: &merged)
            }
        }
        // A marca de título dado pela pessoa segue o título: quem ganhou o título ganha a marca.
        if changedHere.contains(.title) { merged.titleSetByUser = mine.titleSetByUser }
        if textWasMerged, merged.kind == .sticky { merged.title = stickyTitle(for: merged.text) }
        return (
            SharedFieldPolicy.preservingLocalFields(of: local, in: merged),
            collided ? conflictCopy(of: mine, now: now) : nil
        )
    }

    // MARK: O mural

    /// Aplica ao mural deste Mac o que outro Mac fez, sem perder o que esta pessoa fez e o iCloud ainda não recebeu.
    ///
    /// `base` é o mural como o iCloud o conhecia antes desta mudança, com os cartões na forma `SharedFieldPolicy.shared`. Para cada
    /// cartão gravado em outro Mac:
    /// - Se este Mac não o tem e o iCloud também não, é um cartão novo e entra.
    /// - Se este Mac o apagou e a base o tem, ele continua apagado. Mas se o texto ou a lista mudaram lá, o que chegou entra como
    ///   cópia de conflito, para ninguém perder o que escreveu.
    /// - Se o cartão daqui é igual ao da base (não há nada a enviar), vale o que chegou. Senão, os dois são juntos por `mergeItem`.
    ///
    /// Para cada cartão que outro Mac apagou: sai daqui, a não ser que o texto ou a lista tenham mudado neste Mac, e então o
    /// cartão daqui vira uma cópia de conflito. Se um id vem gravado e apagado ao mesmo tempo, vale o apagado.
    ///
    /// Os textos livres e as ligações entre cartões (`Board.connectors`) seguem a mesma ideia, sem juntar por dentro: o apagado aqui
    /// continua apagado, o que mudou aqui fica como está e o resto vale o que chegou. Apagado em outro Mac, sai. A ligação que
    /// perde uma ponta sai no conserto da estrutura (`Board.repairStructure`): a de um cartão que outro Mac apagou e também a do
    /// cartão que virou cópia de conflito, porque a cópia é um cartão novo, com outro id, e não herda as ligações. O mesmo conserto
    /// deixa uma só ligação por sentido de cada par de cartões, a mais antiga, quando dois Macs ligam o mesmo par no mesmo sentido ao mesmo tempo.
    ///
    /// A tinta (`Board.ink`) não vai ao iCloud: fica sempre a daqui, inteira, chegue o que chegar. Um mural de outro Mac sem
    /// tinta não apaga a deste Mac.
    ///
    /// As cópias de conflito entram no fim da lista, por cima. Depois a lista segue a ordem dos números de empilhamento que
    /// chegaram (quem não tem número fica no fim, na ordem em que estava) e a estrutura é consertada (`Board.repairStructure`, que
    /// leva ao mural, por exemplo, o cartão que esta pessoa pôs numa pasta que outra apagou). Se o mural mudou de fato, a versão do
    /// formato passa a ser a que o conteúdo exige; se nada mudou, o mural volta idêntico ao daqui, com a versão que tinha.
    public static func apply(_ remote: RemoteBoardChanges, to local: Board, base: Board, now: Date = .now) -> BoardMergeResult {
        let localItems = firstByID(local.items)
        let baseItems = firstByID(base.items)

        var replacements: [UUID: BoardItem] = [:]
        var removals = Set<UUID>()
        var arrivals: [BoardItem] = []
        var copies: [BoardItem] = []
        var conflictCopies: [UUID: UUID] = [:]

        func keep(_ copy: BoardItem, of originalID: UUID) {
            copies.append(copy)
            conflictCopies[copy.id] = originalID
        }

        for saved in latestByID(remote.savedItems) where !remote.deletedItemIDs.contains(saved.id) {
            switch (localItems[saved.id], baseItems[saved.id]) {
            case (nil, nil):
                arrivals.append(SharedFieldPolicy.preservingLocalFields(of: nil, in: saved))
            case (nil, let original?):
                if differsInContent(saved, original) { keep(conflictCopy(of: saved, now: now), of: saved.id) }
            case (let mine?, let original):
                if let original, SharedFieldPolicy.shared(mine) == SharedFieldPolicy.shared(original) {
                    replacements[saved.id] = SharedFieldPolicy.preservingLocalFields(of: mine, in: saved)
                } else {
                    let result = mergeItem(base: original, local: mine, remote: saved, now: now)
                    replacements[saved.id] = result.merged
                    if let copy = result.conflictCopy { keep(copy, of: saved.id) }
                }
            }
        }

        // Em ordem fixa, para as cópias nascerem sempre na mesma ordem.
        for id in remote.deletedItemIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let mine = localItems[id] else { continue }
            removals.insert(id)
            if let original = baseItems[id], differsInContent(mine, original) { keep(conflictCopy(of: mine, now: now), of: id) }
        }

        var items = local.items.filter { !removals.contains($0.id) }.map { replacements[$0.id] ?? $0 }
        items += arrivals + copies

        // Parte do mural daqui: o que não sincroniza (a tinta) passa como está. As ligações entram antes do conserto, que tira as que
        // perderam uma ponta ou repetem um par.
        var board = local
        board.items = stacked(items, layers: remote.layers)
        board.freeTexts = mergedFreeTexts(remote, local: local, base: base)
        board.connectors = mergedConnectors(remote, local: local, base: base)
        let oldDiagrams = firstByID(base.diagrams)
        for saved in latestByID(remote.savedDiagrams) where !remote.deletedDiagramIDs.contains(saved.id) {
            if let index = board.diagrams.firstIndex(where: { $0.id == saved.id }) {
                let mine = board.diagrams[index]
                // Mudou aqui e lá (ou, sem base, os dois diferem): o daqui vira cópia de conflito, como nos cartões.
                let bothChanged: Bool
                if let original = oldDiagrams[saved.id] {
                    bothChanged = mine != original && saved != original && mine != saved
                    if mine != original && !bothChanged { continue }
                } else {
                    bothChanged = mine != saved
                }
                if bothChanged {
                    var copy = mine
                    copy.id = UUID()
                    copy.position = BoardLayout.clamped(
                        BoardPoint(x: copy.position.x + copyOffset, y: copy.position.y + copyOffset))
                    board.diagrams.append(copy)
                    conflictCopies[copy.id] = saved.id
                }
                board.diagrams[index] = saved
            } else if let original = oldDiagrams[saved.id] {
                if saved != original {
                    var copy = saved
                    copy.id = UUID()
                    board.diagrams.append(copy)
                    conflictCopies[copy.id] = saved.id
                }
            } else {
                board.diagrams.append(saved)
            }
        }
        for id in remote.deletedDiagramIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            if let index = board.diagrams.firstIndex(where: { $0.id == id }) {
                let mine = board.diagrams.remove(at: index)
                if let original = oldDiagrams[id], mine != original {
                    var copy = mine
                    copy.id = UUID()
                    board.diagrams.append(copy)
                    conflictCopies[copy.id] = id
                }
            }
        }
        let repaired = board.repairStructure()
        // Um mural antigo só muda de versão junto com uma mudança de fato (cartão, texto livre, ligação, cópia, conserto ou ordem).
        if board.items != local.items || board.freeTexts != local.freeTexts || board.connectors != local.connectors
            || board.diagrams != local.diagrams
        {
            board.formatVersion = board.requiredFormatVersion
        }
        return BoardMergeResult(board: board, conflictCopies: conflictCopies, repairedItemIDs: repaired)
    }

    // MARK: Interno

    /// Os textos livres daqui com o que chegou. Cada texto livre é um valor só, sem junção por dentro.
    private static func mergedFreeTexts(_ remote: RemoteBoardChanges, local: Board, base: Board) -> [BoardFreeText] {
        var texts = local.freeTexts
        let baseTexts = firstByID(base.freeTexts)
        var indexByID: [UUID: Int] = [:]
        for (index, text) in texts.enumerated() where indexByID[text.id] == nil { indexByID[text.id] = index }

        for saved in latestByID(remote.savedFreeTexts) where !remote.deletedFreeTextIDs.contains(saved.id) {
            if let index = indexByID[saved.id] {
                // Se o texto mudou aqui desde a base, fica o daqui; se não mudou, ou a base não o conhecia, vale o que chegou.
                if let original = baseTexts[saved.id], texts[index] != original { continue }
                texts[index] = saved
            } else if baseTexts[saved.id] == nil {
                // Sem o texto aqui e sem ele na base é um texto novo; com ele na base, foi apagado aqui e continua apagado.
                indexByID[saved.id] = texts.count
                texts.append(saved)
            }
        }
        texts.removeAll { remote.deletedFreeTextIDs.contains($0.id) }
        return texts
    }

    /// As ligações daqui com o que chegou, pela mesma regra do texto livre: cada ligação é um valor só, sem junção por dentro. Esta
    /// lista ainda pode ter ligação sem uma ponta ou repetida num par: quem tira é o conserto da estrutura, no fim de `apply`.
    private static func mergedConnectors(_ remote: RemoteBoardChanges, local: Board, base: Board) -> [BoardConnector] {
        var connectors = local.connectors
        let baseConnectors = firstByID(base.connectors)
        var indexByID: [UUID: Int] = [:]
        for (index, connector) in connectors.enumerated() where indexByID[connector.id] == nil { indexByID[connector.id] = index }

        for saved in latestByID(remote.savedConnectors) where !remote.deletedConnectorIDs.contains(saved.id) {
            if let index = indexByID[saved.id] {
                // Se a ligação mudou aqui desde a base, fica a daqui; se não mudou, ou a base não a conhecia, vale a que chegou.
                if let original = baseConnectors[saved.id], connectors[index] != original { continue }
                connectors[index] = saved
            } else if baseConnectors[saved.id] == nil {
                // Sem a ligação aqui e sem ela na base é uma ligação nova; com ela na base, foi apagada aqui e continua apagada.
                indexByID[saved.id] = connectors.count
                connectors.append(saved)
            }
        }
        connectors.removeAll { remote.deletedConnectorIDs.contains($0.id) }
        return connectors
    }

    /// A lista na ordem de empilhamento dos números do iCloud. Quem não tem número fica no fim, na ordem em que estava.
    private static func stacked(_ items: [BoardItem], layers: [UUID: Double]) -> [BoardItem] {
        var pending = Dictionary(grouping: items, by: \.id).mapValues { ArraySlice($0) }
        return StackingOrder.sorted(items.map(\.id), layers: layers).compactMap { pending[$0]?.popFirst() }
    }

    /// O texto, a lista, as células, as contas/parâmetros de função e a escolha científica de tendência/sobreposição não podem se perder em silêncio.
    private static func differsInContent(_ lhs: BoardItem, _ rhs: BoardItem) -> Bool {
        lhs.text != rhs.text || lhs.checklist != rhs.checklist || differsInCells(lhs, rhs)
            || lhs.plot?.expressions != rhs.plot?.expressions || lhs.plot?.controls != rhs.plot?.controls
            || lhs.table?.chart?.trend != rhs.table?.chart?.trend || lhs.table?.chart?.overlay != rhs.table?.chart?.overlay
    }

    private static func differsInCells(_ lhs: BoardItem, _ rhs: BoardItem) -> Bool {
        lhs.table?.rows != rhs.table?.rows || lhs.table?.columns != rhs.table?.columns
    }

    /// Junta duas versões de um `PlotSnapshot` quando ambos os lados mudaram: preserva mudanças em controles distintos (`a` num Mac, `b`
    /// no outro) e na janela, mas cria cópia de conflito (`nil`) se expressões ou o mesmo controle mudaram de forma incompatível.
    private static func mergePlot(base: PlotSnapshot?, local: PlotSnapshot?, remote: PlotSnapshot?) -> PlotSnapshot? {
        guard let base, let local, let remote else { return nil }
        guard local.expressions == base.expressions, remote.expressions == base.expressions else { return nil }
        let baseByName = Dictionary(base.controls.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let localByName = Dictionary(local.controls.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let remoteByName = Dictionary(remote.controls.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let names = base.controls.map(\.name)
        guard local.controls.map(\.name) == names, remote.controls.map(\.name) == names else { return nil }

        var controls: [PlotSnapshot.Control] = []
        controls.reserveCapacity(names.count)
        for name in names {
            guard let original = baseByName[name], let mine = localByName[name], let theirs = remoteByName[name] else { return nil }
            if mine == original {
                controls.append(theirs)
            } else if theirs == original || mine == theirs {
                controls.append(mine)
            } else {
                // O mesmo parâmetro mudou para valores ou faixas diferentes nos dois Macs.
                return nil
            }
        }
        let horizontal = local.horizontal != base.horizontal ? local.horizontal : remote.horizontal
        let vertical = local.vertical != base.vertical ? local.vertical : remote.vertical
        return PlotSnapshot(expressions: base.expressions, controls: controls, horizontal: horizontal, vertical: vertical)
    }

    /// Junta mudanças concorrentes de tabela quando células e colunas não mudaram: mudanças conflitantes de tendência ou de função
    /// sobreposta geram cópia de conflito (`nil`) em vez de descartar silenciosamente um modelo científico.
    private static func mergeTable(base: TableSnapshot?, local: TableSnapshot?, remote: TableSnapshot?) -> TableSnapshot? {
        guard let base, let local, let remote else { return nil }
        guard local.rows == base.rows, local.columns == base.columns, remote.rows == base.rows, remote.columns == base.columns else {
            return nil
        }
        let baseTrend = base.chart?.trend
        let localTrend = local.chart?.trend
        let remoteTrend = remote.chart?.trend
        let localChangedTrend = localTrend != baseTrend
        let remoteChangedTrend = remoteTrend != baseTrend
        if localChangedTrend && remoteChangedTrend && localTrend != remoteTrend { return nil }

        let baseOverlay = base.chart?.overlay
        let localOverlay = local.chart?.overlay
        let remoteOverlay = remote.chart?.overlay
        let localChangedOverlay = localOverlay != baseOverlay
        let remoteChangedOverlay = remoteOverlay != baseOverlay
        let mergedOverlay: PlotSnapshot?
        if localChangedOverlay && remoteChangedOverlay && localOverlay != remoteOverlay {
            guard let combined = mergePlot(base: baseOverlay, local: localOverlay, remote: remoteOverlay) else { return nil }
            mergedOverlay = combined
        } else {
            mergedOverlay = localChangedOverlay ? localOverlay : remoteOverlay
        }

        // Mantém a precedência do local para escolhas visuais puras, mas preserva a tendência ou sobreposição alterada só no remote.
        var merged = local
        if var chart = merged.chart {
            if !localChangedTrend, remoteChangedTrend {
                guard chart.allowsTrend else { return nil }
                chart.trend = remoteTrend
            }
            if !localChangedOverlay, remoteChangedOverlay {
                guard chart.allowsTrend else { return nil }
                chart.overlay = mergedOverlay
            } else if localChangedOverlay && remoteChangedOverlay && localOverlay != remoteOverlay {
                chart.overlay = mergedOverlay
            }
            merged.chart = chart
        } else if remoteChangedTrend || remoteChangedOverlay {
            return nil
        }
        return merged.isValid ? merged : nil
    }

    /// O título de um post-it para o texto dado, como em `BoardModel.updateSticky`: a primeira linha, ou vazio sem texto.
    private static func stickyTitle(for text: String?) -> String {
        let body = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return body.isEmpty ? "" : ContentClassifier.title(forText: body)
    }

    /// Uma cópia do conteúdo do cartão (a forma `shared`), com id novo, criada `now`, na mesma pasta e um pouco deslocada para não
    /// ficar escondida embaixo do original. O título de um post-it segue o texto, então fica como está.
    ///
    /// É a cópia que a junção faz quando duas versões colidem. Fica pública para a sessão de janela, que guarda o que a pessoa
    /// estava digitando (ou a versão que chegou) do mesmo jeito. Quem a põe no mural cuida da estrutura (`Board.repairStructure`).
    public static func conflictCopy(of item: BoardItem, now: Date) -> BoardItem {
        var copy = SharedFieldPolicy.shared(item)
        copy.id = UUID()
        copy.createdAt = now
        if copy.kind != .sticky {
            copy.title = conflictTitle(for: copy.title)
        }
        if copy.parentID == nil { copy.position = BoardLayout.clamped(shifted(copy.position)) }
        if let place = copy.folderPosition { copy.folderPosition = shifted(place) }
        return copy
    }

    /// Mantém o título da cópia de conflito dentro do limite de 1.000 caracteres exigido pelo pacote, reservando espaço para o sufixo traduzido.
    private static func conflictTitle(for title: String) -> String {
        let format = { (base: String) in
            String(
                localized: "\(base) (cópia de conflito)", bundle: #bundle,
                comment: "Título de um cartão duplicado por conflito de sincronização no iCloud. O valor é o título original do cartão.")
        }
        let full = format(title)
        guard full.count > 1_000 else { return full }
        let suffixLength = format("").count
        let candidate = format(String(title.prefix(max(0, 1_000 - suffixLength))))
        return candidate.count <= 1_000 ? candidate : String(candidate.prefix(1_000))
    }

    private static func shifted(_ point: BoardPoint) -> BoardPoint {
        BoardPoint(x: point.x + copyOffset, y: point.y + copyOffset)
    }

    /// Indexa por id; com id repetido (dado corrompido) vale o primeiro, como em `Board.item(id:)`.
    private static func firstByID<Element: Identifiable>(_ elements: [Element]) -> [UUID: Element] where Element.ID == UUID {
        Dictionary(elements.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Sem repetir ids: cada um na posição da primeira vez que aparece e com o valor da última, a gravação mais nova.
    private static func latestByID<Element: Identifiable>(_ elements: [Element]) -> [Element] where Element.ID == UUID {
        var latest: [UUID: Element] = [:]
        var order: [UUID] = []
        for element in elements {
            if latest.updateValue(element, forKey: element.id) == nil { order.append(element.id) }
        }
        return order.compactMap { latest[$0] }
    }

    /// Copia um campo de um cartão para outro. O `switch` é exaustivo de propósito: um campo novo de `BoardItem.Field` não compila
    /// até ser copiado aqui.
    private static func assign(_ field: BoardItem.Field, from source: BoardItem, to target: inout BoardItem) {
        switch field {
        case .kind: target.kind = source.kind
        case .title: target.title = source.title
        case .createdAt: target.createdAt = source.createdAt
        case .parentID: target.parentID = source.parentID
        case .position: target.position = source.position
        case .fileName: target.fileName = source.fileName
        case .text: target.text = source.text
        case .caption: target.caption = source.caption
        case .checklist: target.checklist = source.checklist
        case .stickyColor: target.stickyColor = source.stickyColor
        case .imageMetadata: target.imageMetadata = source.imageMetadata
        case .tag: target.tag = source.tag
        case .keySentences: target.keySentences = source.keySentences
        case .link: target.link = source.link
        case .reminder: target.reminder = source.reminder
        case .music: target.music = source.music
        case .contact: target.contact = source.contact
        case .fileReference: target.fileReference = source.fileReference
        case .appLink: target.appLink = source.appLink
        case .table: target.table = source.table
        case .plot: target.plot = source.plot
        case .colorTag: target.colorTag = source.colorTag
        case .tags: target.tags = source.tags
        case .highlights: target.highlights = source.highlights
        case .attachments: target.attachments = source.attachments
        case .folderPosition: target.folderPosition = source.folderPosition
        case .size: target.size = source.size
        case .titleSetByUser: target.titleSetByUser = source.titleSetByUser
        }
    }
}
