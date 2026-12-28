import Foundation
import Synchronization

/// Escolhe onde colocar um cartão novo no mural sem cobrir os existentes.
public enum BoardLayout {
    /// A maior distância da origem, em cada eixo, que uma posição ou um ponto de tinta guarda: ±1_000_000 pontos do mural.
    /// Negativos são válidos (o mural tem folga à esquerda e acima da origem); a faixa só protege de valores absurdos vindos
    /// de fora, e é a mesma na importação e na tinta.
    public static let maximumCoordinate = 1_000_000.0

    /// O ponto mais à esquerda e acima onde a pessoa põe um cartão, um texto livre ou um traço: a folga antes da origem que o
    /// mural tem em QUALQUER zoom (4 096 pt de tela com o mural ampliado ao máximo, 250 %). Com o mural reduzido a folga é maior,
    /// mas o que ficasse nela sairia da área que dá para rolar ao ampliar de novo. O app confere que vale `CanvasZoom.slack` ÷ 2,5.
    // shortcut: o limite é fixo porque a origem do mural não anda; trocar por uma origem que acompanha o conteúdo se a pessoa
    // precisar de mais espaço à esquerda e acima.
    public static let minimumCoordinate = -4_096.0 / 2.5

    /// Tamanho padrão de um texto livre no mural, usado enquanto a pessoa não escolhe outro tamanho
    /// (`BoardFreeText.size`). Textos livres nunca herdam a proporção de cartões.
    public static let freeTextSize: (width: Double, height: Double) = (width: 240, height: 120)

    /// A régua dos cartões: larguras só de 120 ou 240 pt e alturas de 120, 180 ou 240 (as mesmas do cartão de evento do
    /// Calendário). Um tamanho padrão novo escolhe um desses valores, para dois cartões lado a lado nunca terem medidas sem relação.
    public static let rulerWidths: [Double] = [120, 240]
    public static let rulerHeights: [Double] = [120, 180, 240]

    /// Tamanho padrão de um cartão no mural, por tipo (largura, altura). O de um cartão que já existe vem de `size(of:)`,
    /// que leva em conta o tamanho escolhido pela pessoa.
    public static func cardSize(for kind: ItemKind) -> (width: Double, height: Double) {
        switch kind {
        // Sem a proporção do arquivo (`cardSize(for: item)` a usa), a foto e o vídeo partem de um quadrado de lado 240.
        case .image, .video: (240, 240)
        case .audio, .reminder, .contact, .fileReference, .appLink: (240, 120)
        case .text, .checklist, .pdf, .link, .table, .plot: (240, 240)
        case .book: (120, 180)
        case .sticky, .folder: (120, 120)
        case .music: (120, 240)
        }
    }

    /// Tamanho padrão de um cartão que já existe: o do tipo, menos na foto, que segue a proporção do arquivo (lado maior de 240), e
    /// no cartão de app, que muda com o app (o mapa pede mais espaço, e o livro da loja tem o tamanho do livro de arquivo: uma capa
    /// em pé 2:3).
    public static func cardSize(for item: BoardItem) -> (width: Double, height: Double) {
        if item.kind == .image, let meta = item.imageMetadata, meta.pixelWidth > 0, meta.pixelHeight > 0 {
            let longest = 240.0
            let ratio = Double(meta.pixelWidth) / Double(meta.pixelHeight)
            // O lado menor nunca passa abaixo do mínimo do redimensionar: uma panorâmica 20:1 não vira uma faixa de 12 pt.
            let shortest = minimumImageSize.width
            return ratio >= 1
                ? (longest, max(shortest, (longest / ratio).rounded())) : (max(shortest, (longest * ratio).rounded()), longest)
        }
        guard item.kind == .appLink, let appLink = item.appLink else { return cardSize(for: item.kind) }
        switch appLink.app {
        // Todo cartão de lugar do Mapas com referência tem geometria fixa 240 × 240 online e offline (evita salto ao resolver em RAM).
        case .maps where appLink.hasMapLocationReference: return (240, 240)
        // A previsão empilha cabeçalho, cidade, temperatura, condição, máxima e mínima e a marca: não cabe em 120 pt de altura.
        case .weather: return (240, 240)
        case .shortcuts: return (120, 120)
        case .books: return cardSize(for: .book)
        default: return cardSize(for: .appLink)
        }
    }

    // MARK: Tamanho escolhido pela pessoa

    /// Menor tamanho de um post-it solto no mural (60 × 60 pontos): abaixo disso o texto deixa de ser legível e o canto de
    /// redimensionar passaria a cobrir o cartão inteiro.
    public static let minimumStickySize = BoardSize(width: 60, height: 60)

    /// Papel de um post-it novo solto no mural: dá espaço para escrever. O padrão do tipo continua 120, o tamanho dos post-its
    /// antigos sem dimensão gravada; a grade magnética alinha a criação por este tamanho.
    public static let newStickySize = BoardSize(width: 180, height: 180)

    /// Cabe um post-it quadrado de 360 pt ou um papel horizontal mais largo.
    public static let maximumStickySize = BoardSize(width: 480, height: 360)

    public static let minimumImageSize = BoardSize(width: 60, height: 60)
    /// Maior tamanho de uma foto solta no mural (480 × 480 pontos, cerca de três cartões de largura): acima disso uma única foto
    /// esconde os vizinhos. Vale para o arrasto, para o menu "Tamanho" e para o que já estava gravado, que aparece encaixado na caixa.
    public static let maximumImageSize = BoardSize(width: 480, height: 480)

    /// Menor tamanho de uma tabela solta no mural: cabem o título, os nomes das colunas e uma linha.
    public static let minimumTableSize = BoardSize(width: 160, height: 120)

    /// Maior tamanho de uma tabela solta no mural, perto de 35 linhas e 13 colunas. Uma tabela maior que isso continua inteira na
    /// página dela: um cartão com todas as linhas esconderia o mural.
    public static let maximumTableSize = BoardSize(width: 960, height: 720)

    /// Tamanhos oferecidos para uma tabela, do menor ao maior. O primeiro é o padrão. Os nomes mostrados na tela ficam no app.
    public static let tablePresetSizes: [BoardSize] = [
        BoardSize(width: 240, height: 240), BoardSize(width: 480, height: 360), BoardSize(width: 720, height: 480), maximumTableSize,
    ]

    /// Menor tamanho de um texto livre no mural (100 × 60 pontos). É mais largo que alto porque o texto corre em linhas.
    public static let minimumFreeTextSize = BoardSize(width: 100, height: 60)

    /// Maior tamanho de um texto livre no mural (720 × 540 pontos): acima disso uma única anotação passaria a ocupar a janela
    /// inteira. O limite de caracteres (`BoardFreeText.maximumCharacters`) não muda com o tamanho.
    public static let maximumFreeTextSize = BoardSize(width: 720, height: 540)

    /// Lados dos tamanhos quadrados oferecidos para um post-it, do menor ao maior. O primeiro é o padrão (120).
    /// Os nomes mostrados na tela ficam no app.
    public static let stickyPresetSides: [Double] = [120, 180, 240, 360]

    /// Tamanhos oferecidos para um texto livre, do menor ao maior: larguras de 120, 240 e 360 pt, todos de 120 de altura (cabe
    /// o texto de partida). O segundo é o padrão. Os nomes mostrados na tela ficam no app.
    public static let freeTextPresetSizes: [BoardSize] = [
        BoardSize(width: 120, height: 120), BoardSize(width: 240, height: 120), BoardSize(width: 360, height: 120),
    ]

    /// Se a pessoa pode mudar o tamanho de um cartão solto deste tipo.
    public static func isResizable(_ kind: ItemKind) -> Bool {
        limits(for: kind) != nil
    }

    /// Tamanho de um cartão no mural: o escolhido pela pessoa, se o tipo muda de tamanho, ou o padrão do tipo.
    /// Todas as contas de espaço (área ocupada, vagas livres, acerto do clique, mosaico, capa) partem daqui.
    ///
    /// O tamanho guardado passa pelos mesmos limites da normalização. Isso importa para um mural editado por fora ou vindo de
    /// uma versão com outros limites: um cartão sem largura ou sem altura ficaria invisível e impossível de pegar de novo. Uma foto
    /// fora da caixa é encaixada, com a proporção mantida (1200 × 900 aparece 480 × 360); o post-it é limitado por lado.
    public static func size(of item: BoardItem) -> (width: Double, height: Double) {
        if let calendar = calendarCardSize(of: item) { return (width: calendar.size.width, height: calendar.size.height) }
        if supportsSizeSteps(item) {
            let shown = size(of: sizeStep(of: item), for: item)
            return (width: shown.width, height: shown.height)
        }
        guard let limits = limits(for: item.kind), let stored = item.size else { return cardSize(for: item) }
        let shown = bounded(stored, kind: item.kind, limits: limits)
        return (width: shown.width, height: shown.height)
    }

    /// Tamanho de um texto livre no mural: o escolhido pela pessoa ou o quadrado padrão. Vale a mesma proteção de
    /// `size(of:)` contra um tamanho guardado fora dos limites.
    public static func size(of freeText: BoardFreeText) -> (width: Double, height: Double) {
        guard let stored = freeText.size else { return freeTextSize }
        let shown = limited(stored, minimum: minimumFreeTextSize, maximum: maximumFreeTextSize)
        return (width: shown.width, height: shown.height)
    }

    /// O tamanho de um cartão como ele é guardado: arredondado para pontos inteiros e preso aos limites do tipo (um valor
    /// inválido, NaN ou infinito, vira o mínimo). `nil` quando o tamanho é o padrão do tipo, para o mural não passar a exigir
    /// um formato novo (`Board.currentFormatVersion`) sem que ninguém tenha escolhido nada, ou quando o tipo não muda de tamanho.
    public static func normalizedSize(_ size: BoardSize?, for kind: ItemKind) -> BoardSize? {
        normalizedSize(size, for: kind, standard: cardSize(for: kind))
    }

    /// O padrão de uma foto depende do arquivo (`cardSize(for: item)`): quem guarda o tamanho de um cartão que existe compara com ele.
    static func normalizedSize(_ size: BoardSize?, for kind: ItemKind, standard: (width: Double, height: Double)) -> BoardSize? {
        guard let limits = limits(for: kind), let size else { return nil }
        let result = bounded(size, kind: kind, limits: limits)
        return result.width == standard.width && result.height == standard.height ? nil : result
    }

    /// O mesmo de `normalizedSize(_:for:)` para um texto livre, cujo padrão é `freeTextSize`.
    public static func normalizedFreeTextSize(_ size: BoardSize?) -> BoardSize? {
        guard let size else { return nil }
        let result = limited(size, minimum: minimumFreeTextSize, maximum: maximumFreeTextSize)
        return result.width == freeTextSize.width && result.height == freeTextSize.height ? nil : result
    }

    /// Tamanho de um post-it depois de a pessoa arrastar o canto inferior direito dele: o canto de cima, à esquerda, fica parado, e
    /// o tamanho atual (`size(of:)`) cresce ou encolhe o que o ponteiro andou. O resultado já respeita os limites e os pontos
    /// inteiros, e serve tanto para o desenho durante o arrasto quanto para o valor gravado ao soltar. Um cartão que não muda de
    /// tamanho continua com o tamanho atual.
    /// - Parameters:
    ///   - deltaWidth: quanto o ponteiro andou na horizontal, em pontos do mural (para a direita é positivo).
    ///   - deltaHeight: quanto o ponteiro andou na vertical (para baixo é positivo).
    ///   - keepingProportion: mantém a proporção do tamanho atual. O lado que mais andou, em proporção, manda e o outro o acompanha;
    ///     se um limite barra um dos lados, os dois param juntos, e a proporção não se perde.
    public static func resizedSize(
        of item: BoardItem, deltaWidth: Double, deltaHeight: Double, keepingProportion: Bool = false
    ) -> BoardSize {
        let current = size(of: item)
        guard let limits = limits(for: item.kind) else { return BoardSize(width: current.width, height: current.height) }
        let start = BoardSize(width: current.width, height: current.height)
        let maximum = item.kind == .image ? imageResizeMaximum(visibleSize: nil, start: start) : limits.maximum
        return resized(
            from: start, deltaWidth: deltaWidth, deltaHeight: deltaHeight,
            keepingProportion: keepingProportion, minimum: limits.minimum, maximum: maximum)
    }

    /// O mesmo de `resizedSize(of:deltaWidth:deltaHeight:keepingProportion:)` para um texto livre.
    public static func resizedSize(
        of freeText: BoardFreeText, deltaWidth: Double, deltaHeight: Double, keepingProportion: Bool = false
    ) -> BoardSize {
        let current = size(of: freeText)
        return resized(
            from: BoardSize(width: current.width, height: current.height), deltaWidth: deltaWidth, deltaHeight: deltaHeight,
            keepingProportion: keepingProportion, minimum: minimumFreeTextSize, maximum: maximumFreeTextSize)
    }

    /// Quanto o conteúdo de um cartão cresce junto com ele: a raiz quadrada da razão entre a área atual e a padrão. Um post-it de
    /// 220 × 220 (quatro vezes a área de 110 × 110) dá 2, e um de 110 × 220 dá cerca de 1,41. A raiz mantém o texto proporcional
    /// ao papel quando só um dos lados muda, e o resultado fica entre 0,5 e 4 para a letra nunca sumir nem tomar o cartão todo.
    /// Medidas inválidas (zero, negativas, NaN) dão 1, que deixa o conteúdo como está.
    public static func contentScale(width: Double, height: Double, defaultWidth: Double, defaultHeight: Double) -> Double {
        guard width.isFinite, height.isFinite, defaultWidth.isFinite, defaultHeight.isFinite,
            width > 0, height > 0, defaultWidth > 0, defaultHeight > 0
        else { return 1 }
        let ratio = (width * height) / (defaultWidth * defaultHeight)
        return min(max(ratio.squareRoot(), 0.5), 4)
    }

    /// Proporção largura ÷ altura de um cartão na grade da pasta; fotos usam a do arquivo.
    public static func aspectRatio(for item: BoardItem) -> Double {
        if item.kind == .image, let meta = item.imageMetadata, meta.pixelWidth > 0, meta.pixelHeight > 0 {
            return Double(meta.pixelWidth) / Double(meta.pixelHeight)
        }
        return switch item.kind {
        case .image: 0.75
        case .video: 0.8
        case .audio: 2.7
        case .pdf: 0.77
        case .book: 2.0 / 3.0
        case .text, .checklist, .folder: 0.72
        case .sticky: 1.25
        case .table, .plot: 1
        case .link: 0.85
        case .reminder, .contact: 1.6
        case .fileReference: 3.9
        case .appLink: cardSize(for: item).width / cardSize(for: item).height
        case .music: 0.71
        }
    }

    /// Canto inferior direito ocupado pelos cartões soltos; um mural vazio ocupa zero.
    public static func extent(of items: [BoardItem]) -> (width: Double, height: Double) {
        var extent = (width: 0.0, height: 0.0)
        for item in items {
            let itemSize = size(of: item)
            extent.width = max(extent.width, item.position.x + itemSize.width)
            extent.height = max(extent.height, item.position.y + itemSize.height)
        }
        return extent
    }

    /// Extensão ocupada pelos cartões e textos livres do mural.
    public static func extent(
        of items: [BoardItem], freeTexts: [BoardFreeText]
    ) -> (width: Double, height: Double) {
        let itemsExtent = extent(of: items)
        var extent = itemsExtent
        for text in freeTexts {
            let textSize = size(of: text)
            extent.width = max(extent.width, text.position.x + textSize.width)
            extent.height = max(extent.height, text.position.y + textSize.height)
        }
        return extent
    }

    /// Lugar de um texto livre novo, que não encosta em cartões nem em outros textos livres. Com `anchor`, a vaga mais perto dela,
    /// como a dos cartões (`importPositions`, também com a preferência pela área `visible`); sem âncora, ou sem vaga em volta, a
    /// primeira célula livre da grade a partir de `origin` (ou do lugar centrado na âncora). O texto novo tem o tamanho padrão; quem
    /// já está no mural ocupa o tamanho que tem.
    public static func freeTextPosition(
        avoiding items: [BoardItem], freeTexts: [BoardFreeText], anchor: BoardPoint? = nil, within visible: BoardRect? = nil,
        origin: BoardPoint = BoardPoint(x: 80, y: 80), step: Double = 40,
        columns: Int = 24, gap: Double = 24
    ) -> BoardPoint {
        var occupied: [(BoardPoint, (width: Double, height: Double))] = []
        occupied.reserveCapacity(items.count + freeTexts.count)
        for item in items {
            occupied.append((item.position, size(of: item)))
        }
        for freeText in freeTexts {
            occupied.append((freeText.position, size(of: freeText)))
        }
        let start = anchor.map { BoardPoint(x: $0.x - freeTextSize.width / 2, y: $0.y - freeTextSize.height / 2) }
        if let start, let near = nearestFreePosition(size: freeTextSize, around: start, avoiding: occupied, within: visible, gap: gap) {
            return near
        }
        return freePosition(
            size: freeTextSize, avoiding: occupied, origin: start.map(clamped) ?? origin, step: step, columns: columns, gap: gap)
    }

    /// Texto livre sob um ponto; em sobreposição, vale o último da lista.
    public static func freeTextID(
        at point: BoardPoint, among texts: [BoardFreeText], excluding excluded: UUID? = nil
    ) -> UUID? {
        for text in texts.reversed() {
            guard text.id != excluded else { continue }
            let textSize = size(of: text)
            if point.x >= text.position.x && point.x < text.position.x + textSize.width
                && point.y >= text.position.y && point.y < text.position.y + textSize.height
            {
                return text.id
            }
        }
        return nil
    }

    /// Retângulo delimitador ocupado pelos cartões soltos; um mural vazio devolve nulo.
    public static func bounds(of items: [BoardItem]) -> (minX: Double, minY: Double, maxX: Double, maxY: Double)? {
        guard let first = items.first else { return nil }
        let firstSize = size(of: first)
        var minX = first.position.x
        var minY = first.position.y
        var maxX = first.position.x + firstSize.width
        var maxY = first.position.y + firstSize.height
        for item in items.dropFirst() {
            let itemSize = size(of: item)
            minX = min(minX, item.position.x)
            minY = min(minY, item.position.y)
            maxX = max(maxX, item.position.x + itemSize.width)
            maxY = max(maxY, item.position.y + itemSize.height)
        }
        return (minX: minX, minY: minY, maxX: maxX, maxY: maxY)
    }

    /// Centro da área ocupada pelos cartões soltos; um mural vazio devolve (0, 0).
    public static func center(of items: [BoardItem]) -> BoardPoint {
        guard let b = bounds(of: items) else { return .zero }
        return BoardPoint(x: (b.minX + b.maxX) / 2, y: (b.minY + b.maxY) / 2)
    }

    /// Percorre uma grade (passo fixo) e devolve a primeira célula que não encosta em ninguém. O cartão novo tem o tamanho
    /// padrão do tipo; os que já estão no mural ocupam o tamanho que têm.
    public static func freePosition(
        for kind: ItemKind,
        avoiding items: [BoardItem],
        origin: BoardPoint = BoardPoint(x: 80, y: 80),
        step: Double = 40,
        columns: Int = 24,
        gap: Double = 24
    ) -> BoardPoint {
        let newSize = cardSize(for: kind)
        var occupied: [(BoardPoint, (width: Double, height: Double))] = []
        occupied.reserveCapacity(items.count)
        for item in items {
            occupied.append((item.position, size(of: item)))
        }
        return freePosition(
            size: newSize, avoiding: occupied, origin: origin, step: step, columns: columns, gap: gap)
    }

    /// O mesmo de `freePosition(for:avoiding:)` para um cartão que já existe e volta ao mural (saindo de uma pasta): a vaga é
    /// procurada com o tamanho que ele tem (`size(of:)`), para um post-it redimensionado não cair por cima dos vizinhos.
    public static func freePosition(for item: BoardItem, avoiding items: [BoardItem]) -> BoardPoint {
        var occupied: [(BoardPoint, (width: Double, height: Double))] = []
        occupied.reserveCapacity(items.count)
        for other in items {
            occupied.append((other.position, size(of: other)))
        }
        return freePosition(size: size(of: item), avoiding: occupied, origin: BoardPoint(x: 80, y: 80))
    }

    /// Variante usada por lotes, que preserva o tamanho real de cada cartão já ocupado.
    private static func freePosition(
        size: (width: Double, height: Double),
        avoiding occupied: [(BoardPoint, (width: Double, height: Double))],
        origin: BoardPoint,
        step: Double = 40,
        columns: Int = 24,
        gap: Double = 24
    ) -> BoardPoint {
        let origin = withinLimits(origin)
        let step = step.isFinite ? max(1, step) : 40
        let columns = max(1, columns)
        var cell = GridCell(row: 0, column: 0)
        return freePosition(size: size, avoiding: occupied, origin: origin, step: step, columns: columns, gap: gap, from: &cell)
    }

    /// Uma célula da grade de `freePosition`, por linha e coluna.
    private struct GridCell {
        var row: Int
        var column: Int
    }

    /// A busca da grade a partir de `cell`, que sai como a célula da vaga achada. Num lote, com o mesmo tamanho e a mesma origem,
    /// as células antes dela continuam ocupadas (os ocupados só crescem): o cartão seguinte retoma dali com a mesma resposta da
    /// busca do zero, sem varrer de novo as linhas cheias.
    private static func freePosition(
        size: (width: Double, height: Double),
        avoiding occupied: [(BoardPoint, (width: Double, height: Double))],
        origin: BoardPoint, step: Double = 40, columns: Int = 24, gap: Double = 24, from cell: inout GridCell
    ) -> BoardPoint {
        // Depois das 200 primeiras linhas (a grade de reserva de um lote enorme), a busca continua a partir da linha do cartão mais
        // baixo, sempre dentro de `maximumCoordinate`, em vez de empilhar o resto sobreposto.
        // Só valores finitos e dentro do mural: um cartão com coordenada estranha (iCloud, arquivo de fora) derrubaria o `Int`.
        let lowestTop = withinLimits(BoardPoint(x: 0, y: occupied.lazy.map(\.0.y).filter(\.isFinite).max() ?? origin.y)).y
        let resumeRow = max(200, Int(((lowestTop - origin.y) / step).rounded(.down)))
        let lastRow = Int(((maximumCoordinate - size.height - origin.y) / step).rounded(.down))
        var row = cell.row
        var column = cell.column
        while row <= lastRow {
            // As linhas entre a 200 e a do cartão mais baixo são puladas também ao retomar de uma célula guardada.
            if row >= 200 && row < resumeRow { (row, column) = (resumeRow, 0) }
            while column < columns {
                let candidate = BoardPoint(x: origin.x + Double(column) * step, y: origin.y + Double(row) * step)
                // Ao bater num cartão, pula as colunas que ainda o cruzam (mesma linha, mesmo cartão): o resultado é o mesmo.
                if let blocker = occupied.first(where: { overlaps(candidate, size, $0.0, $0.1, gap: gap) }) {
                    let clearX = withinLimits(BoardPoint(x: blocker.0.x + blocker.1.width + gap, y: 0)).x
                    column = max(column + 1, Int(((clearX - origin.x) / step).rounded(.up)))
                } else {
                    cell = GridCell(row: row, column: column)
                    return candidate
                }
            }
            row += 1
            column = 0
        }
        cell = GridCell(row: row, column: 0)
        // Sem vaga: a reserva também respeita o limite do mural, por mais obstáculos que haja.
        return withinLimits(BoardPoint(x: origin.x, y: origin.y + Double(occupied.count) * step))
    }

    /// Distribui um lote perto da âncora indicada, usando o centro da janela ou o ponto real de drop como referência: cada cartão
    /// fica na vaga mais perto dela (`nearestFreePosition`), centrado na âncora quando o lugar está livre. Sem âncora, ou sem vaga em
    /// volta, vale a grade (`freePosition`). Os cartões do lote têm o tamanho padrão do tipo; os que já estão no mural ocupam o tamanho
    /// que têm.
    ///
    /// `visible` é a parte do mural que a janela mostra sem nada por cima: com ela, vale a vaga mais perto em que o cartão cabe
    /// INTEIRO ali, e só sem nenhuma assim a mais perto de fora. Sem ela, com o centro ocupado, a vaga mais perto podia ficar
    /// debaixo da barra da janela, onde ninguém vê o cartão novo.
    public static func importPositions(
        kinds: [ItemKind], anchor: BoardPoint?, avoiding items: [BoardItem], within visible: BoardRect? = nil, gap: Double = 24
    ) -> [BoardPoint] {
        importPositions(sizes: kinds.map { cardSize(for: $0) }, anchor: anchor, avoiding: items, within: visible, gap: gap)
    }

    /// O mesmo de `importPositions(kinds:anchor:avoiding:gap:)` com o tamanho de cada cartão do lote (`size(of:)` do item).
    /// `extra` são outros elementos do mural que também ocupam lugar (textos livres, diagramas), com o canto e o tamanho de cada um.
    public static func importPositions(
        sizes: [(width: Double, height: Double)], anchor: BoardPoint?, avoiding items: [BoardItem],
        alsoAvoiding extra: [(BoardPoint, (width: Double, height: Double))] = [], within visible: BoardRect? = nil, gap: Double = 24
    ) -> [BoardPoint] {
        var occupied: [(BoardPoint, (width: Double, height: Double))] = extra
        occupied.reserveCapacity(items.count + extra.count + sizes.count)
        for item in items {
            occupied.append((item.position, size(of: item)))
        }
        var result: [BoardPoint] = []
        result.reserveCapacity(sizes.count)
        // Por tamanho, onde a busca em anéis e a da grade pararam: com a mesma âncora e o mesmo tamanho, o que estava ocupado
        // continua ocupado, e cada cartão do lote retoma dali (soltar 300 fotos refazia o anel esgotado e a grade cheia para cada uma).
        var ringIndices: [BoardSize: Int] = [:]
        // A volta sem a área, quando dentro dela não sobrou vaga: o índice próprio, porque o da área pulou lugares livres de fora.
        var outsideRingIndices: [BoardSize: Int] = [:]
        var gridCells: [BoardSize: GridCell] = [:]
        for newSize in sizes {
            let key = BoardSize(width: newSize.width, height: newSize.height)
            var cell = gridCells[key] ?? GridCell(row: 0, column: 0)
            let position: BoardPoint
            if let anchor {
                // A posição guardada é o canto: a primeira vaga tentada centra o cartão na âncora.
                let start = BoardPoint(x: anchor.x - newSize.width / 2, y: anchor.y - newSize.height / 2)
                var ringIndex = ringIndices[key] ?? 0
                var found = nearestFreePosition(
                    size: newSize, around: start, avoiding: occupied, within: visible, gap: gap, from: &ringIndex)
                ringIndices[key] = ringIndex
                if found == nil, visible != nil {
                    var outsideIndex = outsideRingIndices[key] ?? 0
                    found = nearestFreePosition(size: newSize, around: start, avoiding: occupied, gap: gap, from: &outsideIndex)
                    outsideRingIndices[key] = outsideIndex
                }
                position = found ?? freePosition(size: newSize, avoiding: occupied, origin: clamped(start), gap: gap, from: &cell)
            } else {
                position = freePosition(size: newSize, avoiding: occupied, origin: BoardPoint(x: 80, y: 80), gap: gap, from: &cell)
            }
            gridCells[key] = cell
            result.append(position)
            occupied.append((position, newSize))
        }
        return result
    }

    /// Passo da busca em anéis, em pontos do mural: o mesmo da grade.
    private static let ringStep = 40.0
    /// Até quantos passos a busca em anéis vai: 30 × 40 = 1 200 pt, mais que meia janela no zoom 100 %.
    private static let ringRadius = 30
    /// Os deslocamentos da busca em anéis, do centro para fora (o mais perto primeiro). Na mesma distância, o mais perto da
    /// horizontal vem antes, depois o da direita e o de cima, para o mural crescer como se lê e para longe da barra de criar.
    private static let ringOffsets: [(x: Double, y: Double)] = {
        var steps: [(x: Int, y: Int)] = []
        for y in -ringRadius...ringRadius {
            for x in -ringRadius...ringRadius where x * x + y * y <= ringRadius * ringRadius {
                steps.append((x, y))
            }
        }
        return steps.sorted { ($0.x * $0.x + $0.y * $0.y, abs($0.y), -$0.x, $0.y) < ($1.x * $1.x + $1.y * $1.y, abs($1.y), -$1.x, $1.y) }
            .map { (x: Double($0.x) * ringStep, y: Double($0.y) * ringStep) }
    }()

    /// A vaga mais perto de `start` (o canto que centra o elemento novo na âncora), em anéis cada vez maiores; `nil` se nenhuma
    /// posição até `ringRadius` passos está livre. Só os vizinhos ao alcance da busca entram na conta, para um mural grande não
    /// pesar em cada cartão novo. Com `visible`, a mais perto inteira dentro dela e, sem nenhuma, a mais perto de fora.
    private static func nearestFreePosition(
        size: (width: Double, height: Double), around start: BoardPoint,
        avoiding occupied: [(BoardPoint, (width: Double, height: Double))], within visible: BoardRect?, gap: Double
    ) -> BoardPoint? {
        var index = 0
        if let inside = nearestFreePosition(size: size, around: start, avoiding: occupied, within: visible, gap: gap, from: &index) {
            return inside
        }
        guard visible != nil else { return nil }
        index = 0
        return nearestFreePosition(size: size, around: start, avoiding: occupied, gap: gap, from: &index)
    }

    /// A busca em anéis a partir do deslocamento `index`, que sai como o da vaga achada (ou o fim da lista, com o anel esgotado):
    /// como na grade, o lote retoma de onde o cartão anterior do mesmo tamanho parou, e um anel esgotado nem é varrido de novo.
    /// Com `visible`, só conta a vaga em que o cartão cabe inteiro nela (o que ficou de fora continua de fora no lote).
    private static func nearestFreePosition(
        size: (width: Double, height: Double), around start: BoardPoint,
        avoiding occupied: [(BoardPoint, (width: Double, height: Double))], within visible: BoardRect? = nil, gap: Double,
        from index: inout Int
    ) -> BoardPoint? {
        guard index < ringOffsets.count else { return nil }
        let reach = Double(ringRadius) * ringStep + gap
        let near = occupied.filter { other in
            other.0.x < start.x + size.width + reach && start.x - reach < other.0.x + other.1.width
                && other.0.y < start.y + size.height + reach && start.y - reach < other.0.y + other.1.height
        }
        while index < ringOffsets.count {
            let offset = ringOffsets[index]
            let candidate = clamped(BoardPoint(x: start.x + offset.x, y: start.y + offset.y))
            let fits =
                visible.map {
                    candidate.x >= $0.minX && candidate.y >= $0.minY && candidate.x + size.width <= $0.maxX
                        && candidate.y + size.height <= $0.maxY
                } ?? true
            if fits, !near.contains(where: { overlaps(candidate, size, $0.0, $0.1, gap: gap) }) { return candidate }
            index += 1
        }
        return nil
    }

    /// Posição vinda de fora (arquivo importado, iCloud) presa a ±`maximumCoordinate` em cada eixo; NaN e infinito viram 0. Só o
    /// que passa do limite muda: posições negativas e com fração são válidas (texto solto à esquerda da origem, post-it à esquerda
    /// do meio da pasta) e o mural interno as guarda assim. Sem ela, uma coordenada enorme derruba as contas de vaga (`Int(...)`).
    public static func withinLimits(_ point: BoardPoint) -> BoardPoint {
        func limit(_ value: Double) -> Double {
            value.isFinite ? min(max(value, -maximumCoordinate), maximumCoordinate) : 0
        }
        return BoardPoint(x: limit(point.x), y: limit(point.y))
    }

    /// Arredonda a posição de um cartão ou texto solto no mural e a mantém depois de `minimumCoordinate`, à esquerda e acima da
    /// origem. É o limite de mover, arrastar o grupo, as setas, criar e mudar de tamanho: o cartão sozinho e o grupo param no mesmo lugar.
    public static func clamped(_ point: BoardPoint) -> BoardPoint {
        func limited(_ value: Double) -> Double {
            if value == -.infinity { return minimumCoordinate.rounded() }
            return value.isFinite ? min(max(value, minimumCoordinate), maximumCoordinate).rounded() + 0 : 0
        }
        return BoardPoint(x: limited(point.x), y: limited(point.y))
    }

    /// Pasta solta sob o ponto, para receber um cartão solto nela. Com pastas sobrepostas vale a de cima (a última da lista).
    /// As bordas esquerda e superior contam como dentro; a direita e a inferior, não.
    /// Pastas não mudam de tamanho: o tamanho é sempre o padrão do tipo.
    /// - Parameter excluded: pasta a ignorar, como a que está sendo arrastada.
    public static func folderID(at point: BoardPoint, among items: [BoardItem], excluding excluded: UUID? = nil) -> UUID? {
        let size = cardSize(for: .folder)
        for item in items.reversed() {
            guard item.kind == .folder, item.parentID == nil, item.id != excluded else { continue }
            if point.x >= item.position.x && point.x < item.position.x + size.width
                && point.y >= item.position.y && point.y < item.position.y + size.height
            {
                return item.id
            }
        }
        return nil
    }

    #if DEBUG || (MURAL_TEST_SUPPORT && !MURAL_PROFILING)
    /// Quantos testes de colisão a busca de vaga fez, para um teste medir o trabalho dela. Vale só dentro de
    /// `$overlapChecks.withValue(...)`, na tarefa de quem mede: os testes que rodam em paralelo não somam nele.
    final class OverlapChecks: Sendable {
        private let storage = Mutex(0)

        var count: Int { storage.withLock { $0 } }

        func increment() { storage.withLock { $0 += 1 } }
    }
    @TaskLocal static var overlapChecks: OverlapChecks?
    #endif

    static func overlaps(
        _ a: BoardPoint, _ sa: (width: Double, height: Double),
        _ b: BoardPoint, _ sb: (width: Double, height: Double), gap: Double
    ) -> Bool {
        #if DEBUG || (MURAL_TEST_SUPPORT && !MURAL_PROFILING)
        overlapChecks?.increment()
        #endif
        return a.x < b.x + sb.width + gap && b.x < a.x + sa.width + gap && a.y < b.y + sb.height + gap && b.y < a.y + sa.height + gap
    }

    // MARK: Proporções de uma foto

    /// Proporções fixas em que o canto de uma foto encaixa, além da proporção da própria foto (`ImageProportion.original`).
    public static let imageProportionPresets: [ImageProportion] = [
        .fixed(width: 1, height: 1), .fixed(width: 4, height: 3), .fixed(width: 3, height: 4), .fixed(width: 3, height: 2),
        .fixed(width: 2, height: 3), .fixed(width: 16, height: 9), .fixed(width: 9, height: 16),
    ]

    /// Quanto a proporção arrastada pode se afastar de uma proporção da lista, como razão, e ainda encaixar nela: 5%. É menos
    /// da metade da distância entre 4:3 e 3:2, as duas mais próximas, então sempre sobra uma faixa livre entre dois encaixes.
    public static let imageProportionSnap = 0.05

    /// Largura ÷ altura de uma proporção para a foto dada. `.original` usa a proporção do arquivo (`aspectRatio(for:)`).
    public static func ratio(of proportion: ImageProportion, for item: BoardItem) -> Double {
        switch proportion {
        case .original: aspectRatio(for: item)
        case .fixed(let width, let height): Double(width) / Double(height)
        }
    }

    /// As proporções em que uma foto encaixa: a dela e as fixas, sem repetir. Uma fixa igual à da foto (uma foto 4:3) dá lugar a
    /// `.original`, que é a que mostra a imagem inteira. Sem as medidas do arquivo, só as fixas.
    public static func imageProportions(for item: BoardItem) -> [ImageProportion] {
        guard let meta = item.imageMetadata, meta.pixelWidth > 0, meta.pixelHeight > 0 else { return imageProportionPresets }
        let original = aspectRatio(for: item)
        return [.original] + imageProportionPresets.filter { abs(log(ratio(of: $0, for: item) / original)) >= 0.01 }
    }

    /// A proporção da lista em que o tamanho atual da foto está, com 1% de folga para o arredondamento em pontos inteiros.
    public static func imageProportion(of item: BoardItem) -> ImageProportion? {
        guard item.kind == .image else { return nil }
        let current = size(of: item)
        let wanted = current.width / current.height
        return imageProportions(for: item).first { abs(log(ratio(of: $0, for: item) / wanted)) < 0.01 }
    }

    /// Tamanho de uma foto depois de a pessoa arrastar o canto inferior direito. Como no post-it, o canto de cima, à esquerda, fica
    /// parado e o tamanho atual cresce ou encolhe o que o ponteiro andou. Perto de uma das `imageProportions(for:)`, o tamanho
    /// encaixa nela: o lado que mais andou, em proporção do tamanho de partida, fica, e o outro se ajusta. É a resistência do
    /// encaixe: a proporção só volta a mudar quando o ponteiro sai da faixa de `imageProportionSnap`. Com a proporção mantida
    /// (Shift), vale a conta do post-it, sem encaixe.
    public static func resizedImageSize(
        of item: BoardItem, deltaWidth: Double, deltaHeight: Double, keepingProportion: Bool = false
    ) -> ImageResize {
        let free = resizedSize(of: item, deltaWidth: deltaWidth, deltaHeight: deltaHeight, keepingProportion: keepingProportion)
        guard item.kind == .image, !keepingProportion, let limits = limits(for: item.kind) else {
            return ImageResize(size: free, proportion: nil)
        }
        let current = size(of: item)
        let maximum = imageResizeMaximum(visibleSize: nil, start: BoardSize(width: current.width, height: current.height))
        return snappedImageSize(free: free, item: item, minimum: limits.minimum, maximum: maximum)
    }

    /// Posição e tamanho de um cartão depois de a pessoa arrastar um dos quatro cantos. O canto oposto fica parado: nos cantos da
    /// esquerda e de cima o deslocamento entra com o sinal trocado e a origem anda o que o tamanho mudou. O tamanho segue as contas
    /// de `resizedSize(of:deltaWidth:deltaHeight:keepingProportion:)` e, numa foto, o encaixe de `resizedImageSize`, qualquer que
    /// seja o canto. O mural vai até `minimumCoordinate`: se o tamanho pedido levasse a origem para antes disso, o tamanho é que fica menor, e
    /// o canto oposto continua onde estava.
    /// - Parameters:
    ///   - deltaWidth: quanto o ponteiro andou na horizontal, em pontos do mural (para a direita é positivo, em qualquer canto).
    ///   - deltaHeight: quanto o ponteiro andou na vertical (para baixo é positivo, em qualquer canto).
    ///   - visibleSize: dimensões visíveis em pontos do mural, depois de dividir pelo zoom; usado somente para imagens.
    public static func resizedFrame(
        of item: BoardItem, corner: ResizeCorner, deltaWidth: Double, deltaHeight: Double, keepingProportion: Bool = false,
        visibleSize: BoardSize? = nil, keepingCalendarSize: CalendarCardSize? = nil
    ) -> (origin: BoardPoint, size: BoardSize, proportion: ImageProportion?) {
        if isCalendarEventCard(item) {
            let frame = resizedCalendarFrame(
                of: item, corner: corner, deltaWidth: deltaWidth, deltaHeight: deltaHeight, keeping: keepingCalendarSize)
            return (frame.origin, frame.size, nil)
        }
        let current = size(of: item)
        let start = BoardSize(width: current.width, height: current.height)
        guard let limits = limits(for: item.kind) else { return (item.position, start, nil) }
        let resizeMaximum = item.kind == .image ? imageResizeMaximum(visibleSize: visibleSize, start: start) : limits.maximum
        let maximum = cappedMaximum(resizeMaximum, minimum: limits.minimum, start: start, origin: item.position, corner: corner)
        let free = resized(
            from: start, deltaWidth: corner.isLeading ? -deltaWidth : deltaWidth, deltaHeight: corner.isTop ? -deltaHeight : deltaHeight,
            keepingProportion: keepingProportion, minimum: limits.minimum, maximum: maximum)
        var result = ImageResize(size: free, proportion: nil)
        if item.kind == .image, !keepingProportion {
            result = snappedImageSize(free: free, item: item, minimum: limits.minimum, maximum: maximum)
        }
        return (frameOrigin(item.position, from: start, to: result.size, corner: corner), result.size, result.proportion)
    }

    /// O mesmo de `resizedFrame(of:corner:deltaWidth:deltaHeight:keepingProportion:)` para um texto livre, que não tem encaixe de
    /// proporção.
    public static func resizedFrame(
        of freeText: BoardFreeText, corner: ResizeCorner, deltaWidth: Double, deltaHeight: Double, keepingProportion: Bool = false
    ) -> (origin: BoardPoint, size: BoardSize) {
        let current = size(of: freeText)
        let start = BoardSize(width: current.width, height: current.height)
        let maximum = cappedMaximum(
            maximumFreeTextSize, minimum: minimumFreeTextSize, start: start, origin: freeText.position, corner: corner)
        let resizedTo = resized(
            from: start, deltaWidth: corner.isLeading ? -deltaWidth : deltaWidth, deltaHeight: corner.isTop ? -deltaHeight : deltaHeight,
            keepingProportion: keepingProportion, minimum: minimumFreeTextSize, maximum: maximum)
        return (frameOrigin(freeText.position, from: start, to: resizedTo, corner: corner), resizedTo)
    }

    /// Tamanho de uma foto numa proporção, mantendo o lado maior do tamanho atual e os limites. É o que o menu "Tamanho"
    /// oferece como alternativa ao arrasto do canto. `nil` se o cartão não é uma foto.
    public static func imageSize(for item: BoardItem, in proportion: ImageProportion) -> BoardSize? {
        guard item.kind == .image, let limits = limits(for: item.kind) else { return nil }
        let current = size(of: item)
        let longest = max(current.width, current.height)
        let target = ratio(of: proportion, for: item)
        let raw =
            target >= 1
            ? BoardSize(width: longest, height: longest / target)
            : BoardSize(width: longest * target, height: longest)
        let fit = fitted(raw, minimum: limits.minimum, maximum: limits.maximum)
        return limited(fit, minimum: limits.minimum, maximum: limits.maximum)
    }

    // MARK: Interno

    /// O encaixe de uma foto na proporção mais próxima da lista (`imageProportions(for:)`), a partir do tamanho livre. O lado que mais
    /// andou, em proporção do tamanho atual, fica, e o outro se ajusta; vale para qualquer canto, porque `free` já vem com o sinal certo.
    private static func snappedImageSize(free: BoardSize, item: BoardItem, minimum: BoardSize, maximum: BoardSize) -> ImageResize {
        let wanted = free.width / free.height
        let nearest = imageProportions(for: item)
            .map { (proportion: $0, distance: abs(log(ratio(of: $0, for: item) / wanted))) }
            .min { $0.distance < $1.distance }
        guard let nearest, nearest.distance <= log(1 + imageProportionSnap) else { return ImageResize(size: free, proportion: nil) }
        let start = size(of: item)
        let target = ratio(of: nearest.proportion, for: item)
        let widthLeads = abs(free.width / start.width - 1) >= abs(free.height / start.height - 1)
        let snapped =
            widthLeads
            ? BoardSize(width: free.width, height: free.width / target)
            : BoardSize(width: free.height * target, height: free.height)
        let fit = fitted(snapped, minimum: minimum, maximum: maximum)
        return ImageResize(size: limited(fit, minimum: minimum, maximum: maximum), proportion: nearest.proportion)
    }

    /// A área visível está em pontos do mural, já dividida pelo zoom. O teto é a caixa de `maximumImageSize`, mesmo com uma janela
    /// enorme; uma área pequena baixa o teto, mas nunca abaixo do tamanho de partida (`start`, que já cabe na caixa): com a janela
    /// estreita ou o zoom alto, um arrasto para crescer não pode encolher a foto até a área visível. Sem área visível válida, vale a
    /// caixa inteira.
    private static func imageResizeMaximum(visibleSize: BoardSize?, start: BoardSize) -> BoardSize {
        guard let visibleSize, visibleSize.width.isFinite, visibleSize.height.isFinite,
            visibleSize.width > 0, visibleSize.height > 0
        else { return maximumImageSize }
        return BoardSize(
            width: min(max(visibleSize.width.rounded(.down), start.width, minimumImageSize.width), maximumImageSize.width),
            height: min(max(visibleSize.height.rounded(.down), start.height, minimumImageSize.height), maximumImageSize.height))
    }

    /// O maior tamanho que ainda deixa a origem dentro do mural: nos cantos da esquerda e de cima, a borda oposta fica parada e
    /// o elemento só cresce até `minimumCoordinate`. Nunca fica abaixo do mínimo.
    private static func cappedMaximum(
        _ maximum: BoardSize, minimum: BoardSize, start: BoardSize, origin: BoardPoint, corner: ResizeCorner
    ) -> BoardSize {
        let room = BoardSize(
            width: max(origin.x - minimumCoordinate, 0) + start.width, height: max(origin.y - minimumCoordinate, 0) + start.height)
        return BoardSize(
            width: corner.isLeading ? max(min(maximum.width, room.width), minimum.width) : maximum.width,
            height: corner.isTop ? max(min(maximum.height, room.height), minimum.height) : maximum.height)
    }

    /// A origem que mantém o canto oposto parado quando o tamanho vai de `start` para `size`.
    private static func frameOrigin(_ origin: BoardPoint, from start: BoardSize, to size: BoardSize, corner: ResizeCorner) -> BoardPoint {
        BoardPoint(
            x: corner.isLeading ? max(origin.x + start.width - size.width, minimumCoordinate) : origin.x,
            y: corner.isTop ? max(origin.y + start.height - size.height, minimumCoordinate) : origin.y)
    }

    /// Aumenta ou diminui os dois lados juntos, sem mudar a proporção, até caberem entre o mínimo e o máximo. Uma proporção que
    /// não cabe nos dois limites ao mesmo tempo fica com o máximo, e o arredondamento de `limited` resolve o resto.
    private static func fitted(_ size: BoardSize, minimum: BoardSize, maximum: BoardSize) -> BoardSize {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return size }
        let shrink = min(1, maximum.width / size.width, maximum.height / size.height)
        let grow = max(1, minimum.width / size.width, minimum.height / size.height)
        let factor = shrink < 1 ? shrink : grow
        return BoardSize(width: size.width * factor, height: size.height * factor)
    }

    /// Menor e maior tamanho de um tipo que muda de tamanho; `nil` para os que não mudam.
    private static func limits(for kind: ItemKind) -> (minimum: BoardSize, maximum: BoardSize)? {
        switch kind {
        case .sticky: (minimumStickySize, maximumStickySize)
        case .image: (minimumImageSize, maximumImageSize)
        case .table, .plot: (minimumTableSize, maximumTableSize)
        default: nil
        }
    }

    /// Os limites do tipo: a foto é encaixada na caixa com a proporção mantida e o post-it é limitado por lado.
    private static func bounded(_ size: BoardSize, kind: ItemKind, limits: (minimum: BoardSize, maximum: BoardSize)) -> BoardSize {
        let candidate = kind == .image ? fitted(size, minimum: limits.minimum, maximum: limits.maximum) : size
        return limited(candidate, minimum: limits.minimum, maximum: limits.maximum)
    }

    /// Arredonda o tamanho para pontos inteiros e o prende entre o mínimo e o máximo; NaN e infinito viram o mínimo.
    private static func limited(_ size: BoardSize, minimum: BoardSize, maximum: BoardSize) -> BoardSize {
        BoardSize(
            width: limited(size.width, minimum: minimum.width, maximum: maximum.width),
            height: limited(size.height, minimum: minimum.height, maximum: maximum.height))
    }

    private static func limited(_ value: Double, minimum: Double, maximum: Double) -> Double {
        guard value.isFinite else { return minimum }
        return min(max(value.rounded(), minimum), maximum)
    }

    /// A conta de `resizedSize(of:deltaWidth:deltaHeight:keepingProportion:)`, igual para qualquer tipo de elemento.
    private static func resized(
        from start: BoardSize, deltaWidth: Double, deltaHeight: Double, keepingProportion: Bool,
        minimum: BoardSize, maximum: BoardSize
    ) -> BoardSize {
        guard deltaWidth.isFinite, deltaHeight.isFinite, start.width > 0, start.height > 0 else { return start }
        let wantedWidth = start.width + deltaWidth
        let wantedHeight = start.height + deltaHeight
        guard keepingProportion else {
            return limited(BoardSize(width: wantedWidth, height: wantedHeight), minimum: minimum, maximum: maximum)
        }
        // O lado que mais andou, em proporção do tamanho de partida, decide quanto o todo cresce; o outro o acompanha.
        let widthFactor = wantedWidth / start.width
        let heightFactor = wantedHeight / start.height
        let wanted = abs(widthFactor - 1) >= abs(heightFactor - 1) ? widthFactor : heightFactor
        // O fator também respeita os limites dos dois lados juntos: prender só um deles desmancharia a proporção.
        let lowest = max(minimum.width / start.width, minimum.height / start.height)
        let highest = min(maximum.width / start.width, maximum.height / start.height)
        let factor = lowest <= highest ? min(max(wanted, lowest), highest) : 1
        return limited(BoardSize(width: start.width * factor, height: start.height * factor), minimum: minimum, maximum: maximum)
    }
}
