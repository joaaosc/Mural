import CoreGraphics

/// A faixa da página da pasta que fica montada, em degraus.
///
/// A rolagem entrega um valor novo a cada quadro, mas a faixa só muda de degrau a cada meia tela: `onScrollGeometryChange` só
/// avisa a página quando o valor devolvido muda, então a página é refeita por degrau (poucas vezes por rolagem) e não por quadro.
/// A folga é de pelo menos uma tela inteira para cada lado, para o cartão já estar montado quando entra na área visível.
nonisolated struct FolderVisibleBand: Equatable, Sendable {
    /// Altura de um degrau: meia tela, nunca menos de 150 pt.
    let step: CGFloat
    /// Degraus (contados do topo do conteúdo) onde estão a borda de cima e a de baixo da área visível.
    let first: Int
    let last: Int

    /// Antes da primeira leitura da rolagem: o começo da página.
    static let initial = FolderVisibleBand(step: 400, first: 0, last: 2)

    init(step: CGFloat, first: Int, last: Int) {
        self.step = step
        self.first = first
        self.last = last
    }

    /// - Parameters:
    ///   - visibleRect: a área visível no espaço do conteúdo (`ScrollGeometry.visibleRect`).
    ///   - containerHeight: a altura útil da rolagem.
    init(visibleRect: CGRect, containerHeight: CGFloat) {
        let height = containerHeight.isFinite ? containerHeight : 0
        let step = max((height / 2).rounded(), 150)
        self.step = step
        self.first = Self.bucket(visibleRect.minY, step: step)
        self.last = max(Self.bucket(visibleRect.maxY, step: step), first)
    }

    /// A faixa montada, no espaço do conteúdo: dois degraus antes do primeiro e três depois do último (folga de 1 a 2 telas).
    var mountedRange: ClosedRange<CGFloat> {
        (CGFloat(first - 2) * step)...(CGFloat(last + 3) * step)
    }

    /// O meio da faixa visível, no espaço do conteúdo.
    var centerY: CGFloat { CGFloat(first + last + 1) * step / 2 }

    private static func bucket(_ y: CGFloat, step: CGFloat) -> Int {
        guard y.isFinite, step.isFinite, step > 0 else { return 0 }
        // A posição vem da rolagem (e o conteúdo, de fora): finita mas enorme estoura o `Int`. O teto fica muito além de qualquer pasta.
        return Int(min(max((y / step).rounded(.down), -1e9), 1e9))
    }
}
