import AppKit
import QuartzCore

/// A rolagem do editor de texto. Ela começa no alto da janela, por baixo da barra de ferramentas (o recuo de cima, que o sistema
/// calcula pela barra, deixa a primeira linha à vista no repouso): ao rolar, o texto entra na faixa da barra, onde o vidro dos
/// botões o refrata, e se dissolve até a borda de baixo deles, para os botões nunca ficarem sobre letras. A dissolução é uma
/// máscara de opacidade só do que rola (nada fosco entre o texto e o vidro), presa à rolagem e não ao texto.
///
/// Com a barra de busca aberta (ela fica logo abaixo da barra da janela) a máscara sai, para não apagar a própria busca.
final class EditorScrollView: NSScrollView {
    /// Quanto acima da borda de baixo da barra o texto já some de todo: a borda de baixo dos botões (8 pt acima da barra), como
    /// nas listas do Buvard. Com 16 pt a rampa ficava curta e a linha parecia cortada.
    static let clearOverlap: CGFloat = 8
    /// O comprimento da rampa, o mesmo da dissolução das listas do Buvard: termina onde a primeira linha fica no repouso (o recuo
    /// de 16 pt do texto), que fica inteira.
    static let rampLength: CGFloat = 24

    private let dissolve = CAGradientLayer()

    override func tile() {
        super.tile()
        updateDissolve()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDissolve()
    }

    private func updateDissolve() {
        let topInset = max(contentInsets.top, safeAreaInsets.top)
        wantsLayer = true
        guard let layer, topInset > 0.5, !isFindBarVisible, bounds.height > topInset else {
            layer?.mask = nil
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dissolve.frame = layer.bounds
        let height = bounds.height
        let clearEnd = max(0, topInset - Self.clearOverlap) / height
        let rampEnd = min(1, (topInset - Self.clearOverlap + Self.rampLength) / height)
        // A rampa é a mesma curva suave das listas (3t² − 2t³), em oito passos: a reta deixava uma emenda visível.
        let steps = (0...8).map { CGFloat($0) / 8 }
        dissolve.colors = [NSColor.clear.cgColor] + steps.map { NSColor.black.withAlphaComponent($0 * $0 * (3 - 2 * $0)).cgColor }
        dissolve.locations = ([0] + steps.map { clearEnd + (rampEnd - clearEnd) * $0 }).map { NSNumber(value: Double($0)) }
        // A geometria da camada segue a da view: virada, o 0 é o alto.
        dissolve.startPoint = CGPoint(x: 0.5, y: isFlipped ? 0 : 1)
        dissolve.endPoint = CGPoint(x: 0.5, y: isFlipped ? 1 : 0)
        layer.mask = dissolve
        CATransaction.commit()
    }
}
