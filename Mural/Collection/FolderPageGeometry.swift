import CoreGraphics
import Foundation

/// Cartão das colunas da pasta, reduzido ao que o arranjo precisa: a faixa e a proporção.
nonisolated struct FolderPageColumnItem: Equatable, Sendable {
    let id: UUID
    let lane: GalleryLane
    /// Largura ÷ altura do cartão (`BoardLayout.aspectRatio(for:)`).
    let aspectRatio: CGFloat
}

/// Post-it solto na pasta: o lugar guardado (`BoardItem.folderPosition`).
nonisolated struct FolderPageSticky: Equatable, Sendable {
    let id: UUID
    let position: CGPoint
}

/// Onde cada cartão da página da pasta fica, calculado só dos dados (sem views).
///
/// Antes o arranjo saía de medir as views, o que obrigava a montar TODOS os cartões só para saber onde cada um cai. Com a
/// posição vinda dos dados, a página monta apenas os cartões perto da área visível e o resto vira espaço vazio do mesmo
/// tamanho: a altura total e a barra de rolagem não mudam.
nonisolated struct FolderPageGeometry: Sendable {
    /// Recuo da área dos cartões dentro do conteúdo rolável (o `padding` da página): esquerda e topo.
    static let contentOrigin = CGPoint(x: 104, y: 70)

    /// Largura da área dos cartões para a qual o arranjo foi calculado.
    let width: CGFloat
    /// Quadros das colunas e dos post-its soltos, na mesma ordem das listas de entrada, relativos ao canto da área.
    let columnFrames: [CGRect]
    let stickyFrames: [CGRect]
    /// Altura de cada camada (colunas, post-its soltos); a área tem a maior das duas.
    let columnsHeight: CGFloat
    let stickiesHeight: CGFloat
    /// Quadro de cada cartão no espaço do conteúdo rolável (área + recuo), para restauração, seleção e soltar post-it.
    let contentFrameByID: [UUID: CGRect]

    var size: CGSize { CGSize(width: width, height: max(columnsHeight, stickiesHeight)) }

    init(
        width: CGFloat, columns: [FolderPageColumnItem], stickies: [FolderPageSticky],
        metrics: GalleryArrangement.Metrics = .init()
    ) {
        let arrangement = GalleryArrangement(
            width: width, laneCount: columns.count, laneAt: { columns[$0].lane }, metrics: metrics,
            heightForWidth: { index, columnWidth in
                let ratio = columns[index].aspectRatio
                return ratio > 0 && ratio.isFinite ? columnWidth / ratio : columnWidth
            })
        let stickyFrames = stickies.map { StickyPlacement.frame(for: $0.position, width: width) }
        self.width = width
        self.columnFrames = arrangement.frames
        self.stickyFrames = stickyFrames
        self.columnsHeight = arrangement.size.height
        self.stickiesHeight = stickyFrames.reduce(0) { max($0, $1.maxY) }

        var byID: [UUID: CGRect] = [:]
        byID.reserveCapacity(columns.count + stickies.count)
        let origin = Self.contentOrigin
        for (item, frame) in zip(columns, arrangement.frames) {
            byID[item.id] = frame.offsetBy(dx: origin.x, dy: origin.y)
        }
        for (sticky, frame) in zip(stickies, stickyFrames) {
            byID[sticky.id] = frame.offsetBy(dx: origin.x, dy: origin.y)
        }
        self.contentFrameByID = byID
    }

    /// Índices das colunas cujo quadro cruza `range` (faixa vertical no espaço do conteúdo rolável).
    func columnIndices(in range: ClosedRange<CGFloat>) -> [Int] {
        Self.indices(of: columnFrames, in: range.lowerBound - Self.contentOrigin.y...range.upperBound - Self.contentOrigin.y)
    }

    /// Índices dos post-its soltos cujo quadro cruza `range` (o mesmo espaço).
    func stickyIndices(in range: ClosedRange<CGFloat>) -> [Int] {
        Self.indices(of: stickyFrames, in: range.lowerBound - Self.contentOrigin.y...range.upperBound - Self.contentOrigin.y)
    }

    private static func indices(of frames: [CGRect], in range: ClosedRange<CGFloat>) -> [Int] {
        var result: [Int] = []
        for (index, frame) in frames.enumerated() where frame.maxY >= range.lowerBound && frame.minY <= range.upperBound {
            result.append(index)
        }
        return result
    }
}

/// Guarda o último arranjo enquanto a pasta, a revisão do mural e a largura não mudam: o `body` roda a cada passo de um arrasto
/// e não deve refazer o arranjo (nem converter centenas de cartões) toda vez. Não é observável de propósito.
final class FolderPageGeometryCache {
    private struct Key: Equatable {
        var folderID: UUID
        var revision: UInt64
        var width: CGFloat
    }

    private var key: Key?
    private(set) var latest: FolderPageGeometry?
    /// Quantas vezes o arranjo foi refeito; só os testes leem.
    private(set) var buildCount = 0

    /// O arranjo para estas entradas; `make` só roda quando alguma delas mudou desde a última chamada.
    func geometry(
        folderID: UUID, revision: UInt64, width: CGFloat,
        make: () -> (columns: [FolderPageColumnItem], stickies: [FolderPageSticky])
    ) -> FolderPageGeometry {
        let current = Key(folderID: folderID, revision: revision, width: width)
        if key == current, let latest { return latest }
        let input = make()
        let built = FolderPageGeometry(width: width, columns: input.columns, stickies: input.stickies)
        key = current
        latest = built
        buildCount += 1
        return built
    }
}
