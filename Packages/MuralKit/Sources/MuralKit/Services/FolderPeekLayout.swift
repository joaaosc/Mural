import Foundation

/// Onde e como a prévia de uma pasta aparece: o lado da pasta, a forma em que os cartões se arrumam e o quadro de cada um.
public struct FolderPeekPlacement: Hashable, Sendable {
    /// O lado da pasta em que a prévia abre.
    public enum Side: String, CaseIterable, Hashable, Sendable {
        case trailing, leading, below, above
    }

    /// A forma da prévia.
    public enum Arrangement: Hashable, Sendable {
        /// Lado a lado, cada um no tamanho dele e alinhados pelo topo.
        case row
        /// Células iguais em linhas de `columns`, do mais novo (em cima, à esquerda) ao mais antigo. Cada cartão grande
        /// preenche uma célula; post-its seguidos dividem uma, um em cima do outro.
        case grid(columns: Int)
        /// Pilha em arco, como as pilhas do Dock: cada cartão anda e gira um pouco mais que o anterior.
        case fan
    }

    /// Um cartão da prévia.
    public struct Tile: Hashable, Sendable {
        public var id: UUID
        /// Quadro do cartão sem a inclinação, relativo ao canto de cima à esquerda da prévia.
        public var frame: BoardRect
        /// Inclinação em graus em volta do centro do cartão; positivo gira no sentido horário. Só o leque inclina.
        public var rotation: Double

        public init(id: UUID, frame: BoardRect, rotation: Double = 0) {
            self.id = id
            self.frame = frame
            self.rotation = rotation
        }
    }

    public var side: Side
    public var arrangement: Arrangement
    /// Quadro da prévia relativo ao canto de cima à esquerda da pasta; já contém os cartões inclinados do leque.
    public var frame: BoardRect
    /// Os cartões na ordem recebida (o mais novo primeiro).
    public var tiles: [Tile]

    public init(side: Side, arrangement: Arrangement, frame: BoardRect, tiles: [Tile]) {
        self.side = side
        self.arrangement = arrangement
        self.frame = frame
        self.tiles = tiles
    }
}

/// Escolhe o lado e a forma da prévia de uma pasta conforme o espaço visível, os cartões vizinhos e os filhos.
///
/// Tudo em pontos do mural: o zoom do canvas escala o resultado. A conta é pura e determinística (a mesma entrada dá
/// sempre a mesma saída), roda uma vez por pasta sob o ponteiro e só olha os cartões visíveis.
///
/// Regras, nesta ordem:
/// - 3 ou mais filhos: grade de células iguais, com `ceil(√células)` colunas, sempre que possível;
/// - 2 do mesmo tamanho: leque (a forma natural) ou fileira;
/// - 1 ou 2 de tamanhos diferentes: fileira.
///
/// Cada par (lado, forma) ganha uma nota: a fração da prévia dentro do visível, menos metade da fração que cobre outros
/// cartões, menos 0,03 à esquerda, menos 0,05 em cima ou embaixo e menos 0,02 fora da forma natural. Ganha a maior nota; no empate, a
/// ordem fixa (direita, esquerda, embaixo, em cima; fileira, coluna, grade, leque). A prévia nunca cobre a pasta e, quando nada cabe
/// inteiro, fica a que mais cabe.
public enum FolderPeekLayout {
    /// Um filho da pasta e o tamanho com que aparece na prévia.
    public struct Child: Hashable, Sendable {
        public var id: UUID
        public var size: BoardSize
        /// Cartão pequeno (o post-it) que, na grade, não ocupa a célula de uma foto: dois seguidos dividem uma célula.
        public var isCompact: Bool

        public init(id: UUID, size: BoardSize, isCompact: Bool = false) {
            self.id = id
            self.size = size
            self.isCompact = isCompact
        }
    }

    /// Quantos filhos a prévia mostra, no máximo.
    public static let maximumChildren = 9
    /// Escala dos cartões da prévia em relação ao tamanho padrão do tipo.
    public static let tileScale = 0.8
    /// Vão entre a pasta e a prévia nos lados sem leque (à esquerda, embaixo e em cima).
    public static let sideGap = 14.0
    /// Vão entre os cartões da prévia.
    public static let spacing = 10.0
    /// Tamanho nominal do aviso de pasta vazia, para ele também virar ou deslizar quando falta espaço.
    public static let emptySize = BoardSize(width: 240, height: 72)

    /// Quanto cada passo do leque desce (ou sobe), em fração da altura do cartão: os cartões se sobrepõem um pouco, como uma
    /// pilha aberta.
    static let fanStep = 0.72
    /// Quanto o leque se curva para longe da pasta, em fração da largura do cartão, multiplicado pelo quadrado do passo.
    static let fanBend = 0.07
    /// Inclinação acrescentada a cada passo do leque, em graus.
    static let fanTilt = 3.5

    /// Peso da sobreposição com outros cartões na nota.
    static let obstacleWeight = 0.5
    /// Desconto de quem abre à esquerda da pasta.
    static let leadingPenalty = 0.03
    /// Desconto de quem abre embaixo ou em cima da pasta.
    static let verticalPenalty = 0.05
    /// Desconto da forma que não é a natural para os filhos.
    static let shapePenalty = 0.02

    /// O melhor lugar e a melhor forma da prévia.
    /// - Parameters:
    ///   - folder: quadro do cartão da pasta (sem o leque), em pontos do mural.
    ///   - children: os filhos já na escala da prévia e na ordem em que devem aparecer (o mais novo primeiro).
    ///   - visible: a parte do mural visível na janela; vazio quando ainda não foi medida (aí tudo conta como visível).
    ///   - obstacles: quadros dos outros cartões soltos visíveis, sem a própria pasta.
    ///   - trailingGap: vão à direita da pasta, onde o leque dela sai pela borda.
    public static func placement(
        folder: BoardRect,
        children: [Child],
        visible: BoardRect,
        obstacles: [BoardRect],
        trailingGap: Double,
        sideGap: Double = FolderPeekLayout.sideGap,
        spacing: Double = FolderPeekLayout.spacing
    ) -> FolderPeekPlacement {
        // Pasta vazia: a prévia é só o aviso, que ocupa um tamanho nominal e escolhe o lado como qualquer outra.
        let isEmpty = children.isEmpty
        let shapes: (candidates: [FolderPeekPlacement.Arrangement], natural: FolderPeekPlacement.Arrangement) =
            isEmpty ? ([.row], .row) : arrangements(for: children)
        var best: (score: Double, placement: FolderPeekPlacement)?
        for side in FolderPeekPlacement.Side.allCases {
            for arrangement in shapes.candidates {
                let laid: (size: BoardSize, tiles: [FolderPeekPlacement.Tile]) =
                    isEmpty ? (emptySize, []) : layout(children, as: arrangement, side: side, spacing: spacing)
                let start = origin(
                    for: side, size: laid.size, folder: folder, visible: visible, trailingGap: trailingGap, sideGap: sideGap)
                let frame = BoardRect(x: start.x, y: start.y, width: laid.size.width, height: laid.size.height)
                // Garantia contra vão negativo: a prévia nunca cobre a pasta.
                guard frame.overlapArea(with: folder) == 0 else { continue }
                var grade = score(of: frame, visible: visible, obstacles: obstacles)
                grade -= penalty(for: side)
                if arrangement != shapes.natural { grade -= shapePenalty }
                // Só uma nota maior troca a escolha: no empate fica a primeira da ordem fixa.
                if let current = best, grade <= current.score + 1e-9 { continue }
                best = (
                    grade,
                    FolderPeekPlacement(
                        side: side, arrangement: arrangement,
                        frame: frame.offsetBy(dx: -folder.x, dy: -folder.y), tiles: laid.tiles)
                )
            }
        }
        // Com vão não negativo há sempre um candidato; a fileira à direita é a resposta de sempre.
        return best?.placement ?? fallback(folder: folder, trailingGap: trailingGap)
    }

    /// A fileira à direita, sem área: só existe para o caso que não acontece (vão negativo).
    private static func fallback(folder: BoardRect, trailingGap: Double) -> FolderPeekPlacement {
        FolderPeekPlacement(
            side: .trailing, arrangement: .row, frame: BoardRect(x: folder.width + trailingGap, y: 0, width: 0, height: 0),
            tiles: [])
    }

    /// Desconto do lado: a direita é o de sempre; a esquerda é a continuação natural do comportamento horizontal, então
    /// perde menos que embaixo e em cima, o que desfaz o empate entre elas.
    static func penalty(for side: FolderPeekPlacement.Side) -> Double {
        switch side {
        case .trailing: 0
        case .leading: leadingPenalty
        case .below, .above: verticalPenalty
        }
    }

    // MARK: Formas

    /// As formas a experimentar, na ordem fixa do desempate, e a natural para estes filhos. Três ou mais abrem em grade, a
    /// forma que mantém o tamanho da prévia previsível; a coluna (um embaixo do outro) ficava alta e estreita e saiu.
    static func arrangements(
        for children: [Child]
    ) -> (candidates: [FolderPeekPlacement.Arrangement], natural: FolderPeekPlacement.Arrangement) {
        if children.count >= 3 {
            let grid = FolderPeekPlacement.Arrangement.grid(columns: gridColumns(for: cells(of: children).count))
            return ([grid], grid)
        }
        // Com dois filhos do mesmo tamanho o leque continua sendo a forma natural.
        if children.count == 2 && children[0].size == children[1].size { return ([.row, .fan], .fan) }
        return ([.row], .row)
    }

    /// Colunas da grade: o lado do menor quadrado que cabe as células.
    static func gridColumns(for count: Int) -> Int {
        max(1, Int(Double(count).squareRoot().rounded(.up)))
    }

    /// As células da grade. Cartões grandes vêm primeiro, na ordem relativa dos filhos, um por célula. Havendo cartão grande,
    /// os post-its vão sempre para o fim e dividem células entre si, estejam onde estiverem entre os filhos: assim um
    /// post-it nunca ocupa a área de uma foto e a grade não cresce por causa de post-its separados. Até dois post-its
    /// ficam empilhados numa célula; três ou mais, quatro por célula (2×2). Sem nenhum cartão grande, cada post-it tem a
    /// sua célula, do tamanho dele.
    static func cells(of children: [Child]) -> [[Child]] {
        let large = children.filter { !$0.isCompact }
        let compact = children.filter(\.isCompact)
        if large.isEmpty { return compact.map { [$0] } }
        var cells = large.map { [$0] }
        let perCell = compact.count <= 2 ? 2 : 4
        var start = 0
        while start < compact.count {
            let end = min(start + perCell, compact.count)
            cells.append(Array(compact[start..<end]))
            start = end
        }
        return cells
    }

    /// Tamanho da prévia e quadro de cada cartão, relativos ao canto de cima à esquerda da prévia.
    static func layout(
        _ children: [Child], as arrangement: FolderPeekPlacement.Arrangement, side: FolderPeekPlacement.Side,
        spacing: Double
    ) -> (size: BoardSize, tiles: [FolderPeekPlacement.Tile]) {
        switch arrangement {
        case .row:
            return row(children, spacing: spacing)
        case .grid(let columns):
            return evenGrid(children, columns: max(1, columns), spacing: spacing)
        case .fan:
            return fan(children, side: side)
        }
    }

    /// Lado a lado: cada cartão no tamanho dele, alinhados pelo topo.
    private static func row(
        _ children: [Child], spacing: Double
    ) -> (size: BoardSize, tiles: [FolderPeekPlacement.Tile]) {
        var x = 0.0
        let tiles = children.map { child in
            defer { x += child.size.width + spacing }
            return FolderPeekPlacement.Tile(
                id: child.id, frame: BoardRect(x: x, y: 0, width: child.size.width, height: child.size.height))
        }
        let width = children.reduce(0) { $0 + $1.size.width } + spacing * Double(max(children.count - 1, 0))
        return (BoardSize(width: width, height: children.map(\.size.height).max() ?? 0), tiles)
    }

    /// Grade de células iguais, em linhas de `columns`. A célula tem a largura e a altura do maior cartão grande, e todos os
    /// grandes a preenchem: a grade fica regular. Com até dois post-its no total, eles se empilham numa célula, quadrados de
    /// lado `min(largura, (altura − espaço) / 2)`. Com três ou mais, cada célula de post-its é 2×2, de lado
    /// `min((largura − espaço) / 2, (altura − espaço) / 2)`, a mesma medida em todas elas (a última pode ter menos).
    /// Só com post-its, a célula tem o tamanho do post-it.
    private static func evenGrid(
        _ children: [Child], columns: Int, spacing: Double
    ) -> (size: BoardSize, tiles: [FolderPeekPlacement.Tile]) {
        let cells = cells(of: children)
        let large = children.filter { !$0.isCompact }
        let reference = large.isEmpty ? children : large
        let cellWidth = reference.map(\.size.width).max() ?? 0
        let cellHeight = reference.map(\.size.height).max() ?? 0
        let compactCount = children.filter(\.isCompact).count
        let quad = compactCount >= 3
        let side =
            quad
            ? max(0, min((cellWidth - spacing) / 2, (cellHeight - spacing) / 2))
            : max(0, min(cellWidth, (cellHeight - spacing) / 2))
        var tiles: [FolderPeekPlacement.Tile] = []
        for (index, cell) in cells.enumerated() {
            let x = Double(index % columns) * (cellWidth + spacing)
            let y = Double(index / columns) * (cellHeight + spacing)
            if cell[0].isCompact && !large.isEmpty {
                for (position, child) in cell.enumerated() {
                    let column = quad ? position % 2 : 0
                    let row = quad ? position / 2 : position
                    let left = x + Double(column) * (side + spacing)
                    let top = y + Double(row) * (side + spacing)
                    tiles.append(
                        FolderPeekPlacement.Tile(
                            id: child.id, frame: BoardRect(x: left, y: top, width: side, height: side)))
                }
            } else {
                tiles.append(
                    FolderPeekPlacement.Tile(
                        id: cell[0].id, frame: BoardRect(x: x, y: y, width: cellWidth, height: cellHeight)))
            }
        }
        let usedColumns = min(columns, cells.count)
        let rows = (cells.count + columns - 1) / columns
        let size = BoardSize(
            width: Double(usedColumns) * cellWidth + spacing * Double(max(usedColumns - 1, 0)),
            height: Double(rows) * cellHeight + spacing * Double(max(rows - 1, 0)))
        return (size, tiles)
    }

    /// O leque: o mais novo encosta na pasta e os seguintes andam para longe dela, cada vez mais curvados e inclinados.
    /// Ao lado da pasta e embaixo ele desce; em cima, sobe, como as pilhas do Dock. À esquerda, curva para a esquerda.
    private static func fan(
        _ children: [Child], side: FolderPeekPlacement.Side
    ) -> (size: BoardSize, tiles: [FolderPeekPlacement.Tile]) {
        let vertical: Double = side == .above ? -1 : 1
        let bend: Double = side == .leading ? -1 : 1
        let width = children[0].size.width
        let height = children[0].size.height
        // Centro, inclinação e meia caixa (já girada) de cada cartão, num referencial em que o mais novo está na origem.
        let placed = children.enumerated().map { index, child in
            let step = Double(index)
            let center = (
                x: width / 2 + bend * fanBend * width * step * step,
                y: vertical * (height / 2 + step * fanStep * height)
            )
            // A inclinação segue a curva: descendo para a direita, o pé do cartão vai para a direita (anti-horário).
            let rotation = -(bend * vertical) * fanTilt * step
            let radians = abs(rotation) * .pi / 180
            let half = (
                x: (width * cos(radians) + height * sin(radians)) / 2,
                y: (width * sin(radians) + height * cos(radians)) / 2
            )
            return (child: child, center: center, rotation: rotation, half: half)
        }
        let minX = placed.map { $0.center.x - $0.half.x }.min() ?? 0
        let maxX = placed.map { $0.center.x + $0.half.x }.max() ?? 0
        let minY = placed.map { $0.center.y - $0.half.y }.min() ?? 0
        let maxY = placed.map { $0.center.y + $0.half.y }.max() ?? 0
        let tiles = placed.map { entry in
            FolderPeekPlacement.Tile(
                id: entry.child.id,
                frame: BoardRect(
                    x: entry.center.x - width / 2 - minX, y: entry.center.y - height / 2 - minY, width: width,
                    height: height),
                rotation: entry.rotation)
        }
        return (BoardSize(width: maxX - minX, height: maxY - minY), tiles)
    }

    // MARK: Lado

    /// Canto de cima à esquerda da prévia, em pontos do mural. Encosta na pasta pelo lado escolhido, com o vão daquele lado,
    /// e começa alinhada ao topo (ou à esquerda) da pasta; se assim sair da janela, desliza ao longo da pasta até caber, sem
    /// deixar de ficar de frente para ela.
    static func origin(
        for side: FolderPeekPlacement.Side, size: BoardSize, folder: BoardRect, visible: BoardRect, trailingGap: Double,
        sideGap: Double
    ) -> BoardPoint {
        switch side {
        case .trailing, .leading:
            let x = side == .trailing ? folder.maxX + trailingGap : folder.minX - sideGap - size.width
            let y = slide(
                length: size.height, along: (folder.minY, folder.maxY),
                within: visible.isEmpty ? nil : (visible.minY, visible.maxY))
            return BoardPoint(x: x, y: y)
        case .below, .above:
            let y = side == .below ? folder.maxY + sideGap : folder.minY - sideGap - size.height
            let x = slide(
                length: size.width, along: (folder.minX, folder.maxX),
                within: visible.isEmpty ? nil : (visible.minX, visible.maxX))
            return BoardPoint(x: x, y: y)
        }
    }

    /// Início de uma faixa de `length` de frente para a pasta (`along`): de preferência no começo dela; se passar do fim do
    /// visível, recua; se ainda começar antes do visível, avança. Nunca sai da faixa em que continua de frente para a pasta.
    private static func slide(
        length: Double, along folder: (min: Double, max: Double), within visible: (min: Double, max: Double)?
    ) -> Double {
        let low = min(folder.min, folder.max - length)
        let high = max(folder.min, folder.max - length)
        var start = folder.min
        if let visible {
            if start + length > visible.max { start = visible.max - length }
            if start < visible.min { start = visible.min }
        }
        return min(max(start, low), high)
    }

    // MARK: Nota

    /// Fração da prévia dentro do visível menos o peso da fração que cobre outros cartões.
    static func score(of frame: BoardRect, visible: BoardRect, obstacles: [BoardRect]) -> Double {
        let area = frame.area
        guard area > 0 else { return 0 }
        let inside = visible.isEmpty ? 1 : frame.overlapArea(with: visible) / area
        let covered = min(1, obstacles.reduce(0) { $0 + frame.overlapArea(with: $1) } / area)
        return inside - obstacleWeight * covered
    }
}
