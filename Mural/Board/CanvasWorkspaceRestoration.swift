import CoreGraphics
import MuralKit
import SwiftUI

/// Fases observáveis da restauração de uma cena. Cada callback carrega o mural e a
/// geração que o iniciou, para que uma janela antiga nunca publique estado noutra.
enum CanvasRestorationPhase: Equatable {
    case loading
    case awaitingLayout
    case applyingZoom
    case applyingPosition
    case ready
}

struct CanvasRestorationToken: Equatable, Sendable {
    let boardID: BoardID
    let generation: UInt64
}

/// A geometria do mural: o que o `ScrollGeometry` do `ScrollView` relata e as contas que dependem só dela.
///
/// O mural rola por baixo da barra da janela e da lista de murais, que o `ScrollView` recebe como recuos (`contentInsets`). Medido no
/// app em 07/11: `visibleRect` é a área INTEIRA, com a faixa sob a barra e a lista (1 240 × 800 numa janela desse tamanho);
/// `containerSize` é a área ÚTIL, o que a janela mostra sem nada por cima (999 × 748 com a lista à mostra, recuos 52 em cima e 241 à
/// esquerda); e `bounds` vale (`contentOffset`, `containerSize`), sem os recuos na origem: não é a área útil, e não é usado.
nonisolated struct CanvasScrollMetrics: Equatable {
    let contentOffset: CGPoint
    let containerSize: CGSize
    let contentSize: CGSize
    let contentInsets: EdgeInsets
    let visibleRect: CGRect

    /// Sem `visibleRect`, vale o do `ScrollGeometry`: a partir da rolagem, a área útil mais os recuos.
    init(
        contentOffset: CGPoint,
        containerSize: CGSize,
        contentSize: CGSize,
        contentInsets: EdgeInsets = EdgeInsets(),
        visibleRect: CGRect? = nil
    ) {
        self.contentOffset = contentOffset
        self.containerSize = containerSize
        self.contentSize = contentSize
        self.contentInsets = contentInsets
        self.visibleRect =
            visibleRect
            ?? CGRect(
                x: contentOffset.x, y: contentOffset.y,
                width: containerSize.width + contentInsets.leading + contentInsets.trailing,
                height: containerSize.height + contentInsets.top + contentInsets.bottom)
    }

    init(_ geometry: ScrollGeometry) {
        contentOffset = geometry.contentOffset
        containerSize = geometry.containerSize
        contentSize = geometry.contentSize
        contentInsets = geometry.contentInsets
        visibleRect = geometry.visibleRect
    }

    /// A área útil, em coordenadas do conteúdo ampliado: a inteira sem os recuos (do tamanho do `containerSize`).
    var usableRect: CGRect {
        CGRect(
            x: visibleRect.minX + contentInsets.leading, y: visibleRect.minY + contentInsets.top,
            width: max(0, visibleRect.width - contentInsets.leading - contentInsets.trailing),
            height: max(0, visibleRect.height - contentInsets.top - contentInsets.bottom))
    }

    /// A rolagem do começo do mural: `origin` (onde os cartões começam na área rolável) no canto da área útil.
    func startOffset(origin: CGPoint) -> CGPoint {
        CGPoint(x: origin.x - contentInsets.leading, y: origin.y - contentInsets.top)
    }

    /// A rolagem que põe `point` (coordenadas do conteúdo ampliado) no meio da área útil, sem limite.
    func offset(centering point: CGPoint) -> CGPoint {
        CGPoint(
            x: point.x - contentInsets.leading - containerSize.width / 2,
            y: point.y - contentInsets.top - containerSize.height / 2)
    }

    /// `offset` dentro do alcance do `ScrollView`: do começo, `−leading, −top`, até a borda do conteúdo encostar na da área inteira.
    /// Com a área rolável ainda sem medida (zero), só o começo vale.
    func clamped(_ offset: CGPoint) -> CGPoint {
        let minX = -contentInsets.leading
        let minY = -contentInsets.top
        let maxX = contentSize.width > 0 ? max(minX, contentSize.width - containerSize.width - contentInsets.leading) : .infinity
        let maxY = contentSize.height > 0 ? max(minY, contentSize.height - containerSize.height - contentInsets.top) : .infinity
        return CGPoint(x: min(max(offset.x, minX), maxX), y: min(max(offset.y, minY), maxY))
    }

    /// A mesma geometria depois de uma rolagem pedida por código: o que o `ScrollGeometry` relatará quando o `ScrollView` chegar.
    func scrolled(to offset: CGPoint) -> CanvasScrollMetrics {
        CanvasScrollMetrics(
            contentOffset: offset, containerSize: containerSize, contentSize: contentSize, contentInsets: contentInsets)
    }

    /// A mesma geometria com o zoom do mural multiplicado por `scale`, antes de o canvas medir de novo: a parte da área rolável que é
    /// dos cartões acompanha o zoom, e as duas folgas de `CanvasZoom.slack` pontos de tela não (`CanvasZoom.Area`). Uma área menor
    /// que as duas folgas (sem medida, ou que não é a do canvas) fica como está.
    func zoomed(by scale: CGFloat) -> CanvasScrollMetrics {
        func scaled(_ length: CGFloat) -> CGFloat {
            let slack = 2 * CanvasZoom.slack
            return length >= slack ? (length - slack) * scale + slack : length
        }
        return CanvasScrollMetrics(
            contentOffset: contentOffset, containerSize: containerSize,
            contentSize: CGSize(width: scaled(contentSize.width), height: scaled(contentSize.height)),
            contentInsets: contentInsets, visibleRect: visibleRect)
    }

    /// O ponto do conteúdo ampliado sob `location`, uma posição local da view do mural: a pinça (`MagnifyGesture` no `ScrollView`
    /// do `BoardCanvasView`) e o soltar (`dropDestination` e `onDrop` no `boardContent` do `RootView`). O quadro dessas views começa
    /// no canto da área útil, não no da área inteira: medido no app em 07/11, (241, 52, 999, 748) com a lista de murais à mostra e
    /// (0, 52, 1 240, 748) sem ela, numa janela de 1 240 × 800.
    func contentPoint(atLocal location: CGPoint) -> CGPoint {
        let usable = usableRect
        return CGPoint(x: usable.minX + location.x, y: usable.minY + location.y)
    }

    /// O ponto que `ScrollPosition.scrollTo(point:)` recebe para o `ScrollView` parar na rolagem `offset`. Pelo mesmo critério de
    /// `contentPoint(atLocal:)`: o `scrollTo(point:)` encosta o ponto no canto da área ÚTIL, e não faz `contentOffset = point`.
    /// Medido no app em 07/11: pedir a rolagem de agora moveu o mural em (0, −52) com a lista escondida e em (−240, −52) com ela à
    /// mostra. O controlador fala em `contentOffset`, como o `ScrollGeometry`; a conversão fica só aqui, na fronteira.
    func scrollToPoint(reaching offset: CGPoint) -> CGPoint {
        CGPoint(x: offset.x + contentInsets.leading, y: offset.y + contentInsets.top)
    }
}

/// Contas em pontos do mural (sem a folga e sem o zoom) sobre a geometria. O ponto persistido está em coordenadas lógicas, não em
/// pontos da janela, portanto sobrevive a resize e zoom.
nonisolated enum CanvasWorkspaceMath {
    /// O centro da área útil, em pontos do mural.
    static func logicalCenter(of metrics: CanvasScrollMetrics, zoom: CGFloat, origin: CGPoint = .zero) -> CGPoint {
        guard zoom > 0 else { return .zero }
        let usable = metrics.usableRect
        return CGPoint(x: (usable.midX - origin.x) / zoom, y: (usable.midY - origin.y) / zoom)
    }

    /// O ponto do mural sob uma posição local da view do mural (ver `CanvasScrollMetrics.contentPoint(atLocal:)`).
    static func logicalPoint(local: CGPoint, in metrics: CanvasScrollMetrics, zoom: CGFloat, origin: CGPoint = .zero) -> CGPoint {
        guard zoom > 0 else { return .zero }
        let point = metrics.contentPoint(atLocal: local)
        return CGPoint(x: (point.x - origin.x) / zoom, y: (point.y - origin.y) / zoom)
    }

    /// A rolagem que põe `center` (ponto do mural) no meio da área útil, dentro do alcance do `ScrollView`: a conta do ajustar à
    /// janela, do clique no minimapa, do revelar da busca e da restauração.
    static func targetOffset(
        centering center: CGPoint, zoom: CGFloat, origin: CGPoint = .zero, in metrics: CanvasScrollMetrics
    ) -> CGPoint {
        metrics.clamped(metrics.offset(centering: CGPoint(x: origin.x + center.x * zoom, y: origin.y + center.y * zoom)))
    }
}

/// Pequena máquina de estados para separar carregamento, aplicação da escala e
/// aplicação da posição. A UI usa-a como barreira contra gravações prematuras.
struct CanvasRestorationStateMachine: Equatable {
    private(set) var phase: CanvasRestorationPhase = .loading
    private(set) var token: CanvasRestorationToken?

    mutating func begin(_ token: CanvasRestorationToken) {
        self.token = token
        phase = .awaitingLayout
    }

    mutating func applyZoom(for token: CanvasRestorationToken) -> Bool {
        guard self.token == token, phase == .awaitingLayout else { return false }
        phase = .applyingZoom
        return true
    }

    mutating func applyPosition(for token: CanvasRestorationToken) -> Bool {
        guard self.token == token, phase == .applyingZoom else { return false }
        phase = .applyingPosition
        return true
    }

    mutating func confirmReady(for token: CanvasRestorationToken) -> Bool {
        guard self.token == token, phase == .applyingPosition else { return false }
        phase = .ready
        return true
    }

    /// Saída de emergência do watchdog: aceita a geometria alcançada em vez de deixar o
    /// canvas sem interação. Só vale depois que a restauração já recebeu layout real.
    mutating func forceReady(for token: CanvasRestorationToken) -> Bool {
        guard self.token == token, phase == .applyingZoom || phase == .applyingPosition else { return false }
        phase = .ready
        return true
    }

    var acceptsPersistence: Bool { phase == .ready }
}
