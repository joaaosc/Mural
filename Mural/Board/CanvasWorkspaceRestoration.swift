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

struct CanvasScrollMetrics: Equatable {
    let contentOffset: CGPoint
    let containerSize: CGSize
    let contentSize: CGSize
    let contentInsets: EdgeInsets
    let visibleRect: CGRect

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
            ?? CanvasWorkspaceMath.visibleRect(contentOffset: contentOffset, viewport: containerSize, contentInsets: contentInsets)
    }

    init(_ geometry: ScrollGeometry) {
        contentOffset = geometry.contentOffset
        containerSize = geometry.containerSize
        contentSize = geometry.contentSize
        contentInsets = geometry.contentInsets
        visibleRect = geometry.visibleRect
    }
}

/// Operações geométricas puras do canvas. O ponto persistido está em coordenadas
/// lógicas, não em pontos físicos da janela, portanto sobrevive a resize e zoom.
///
/// O mural rola por baixo da barra da janela e da lista de murais, que o `ScrollView` recebe como recuos (`contentInsets`). Medido
/// em 07/11 com a barra por cima: recuo de cima 52, `visibleRect` 999 × 800 (a área INTEIRA, com a faixa sob a barra) e
/// `containerSize` 999 × 748 (a área ÚTIL, que a janela mostra sem nada por cima); o quadro do `ScrollView`, onde a pinça e o soltar
/// medem, começa no canto da área útil.
enum CanvasWorkspaceMath {
    /// A área útil, em coordenadas do conteúdo ampliado: a área inteira sem os recuos.
    static func usableRect(visibleRect: CGRect, contentInsets: EdgeInsets) -> CGRect {
        CGRect(
            x: visibleRect.minX + contentInsets.leading, y: visibleRect.minY + contentInsets.top,
            width: max(0, visibleRect.width - contentInsets.leading - contentInsets.trailing),
            height: max(0, visibleRect.height - contentInsets.top - contentInsets.bottom))
    }

    /// A área inteira de uma rolagem, como a do `ScrollGeometry`: a útil (`viewport`, o `containerSize`) mais os recuos.
    static func visibleRect(contentOffset: CGPoint, viewport: CGSize, contentInsets: EdgeInsets) -> CGRect {
        CGRect(
            x: contentOffset.x, y: contentOffset.y,
            width: viewport.width + contentInsets.leading + contentInsets.trailing,
            height: viewport.height + contentInsets.top + contentInsets.bottom)
    }

    /// Converte a posição local entregue por `dropDestination` (espaço da view)
    /// em ponto lógico do mural. `visibleRect` já está no espaço do conteúdo
    /// ampliado, portanto a origem visível e o zoom entram na mesma conta.
    static func logicalPoint(
        localPoint: CGPoint, visibleRect: CGRect, zoom: CGFloat, origin: CGPoint = .zero
    ) -> CGPoint {
        guard zoom > 0 else { return .zero }
        return CGPoint(
            x: (visibleRect.minX + localPoint.x - origin.x) / zoom,
            y: (visibleRect.minY + localPoint.y - origin.y) / zoom)
    }

    /// O centro da área útil em pontos do mural. `viewport` é o tamanho da área INTEIRA (`visibleRect.size`): os recuos saem dele.
    static func logicalCenter(
        contentOffset: CGPoint,
        viewport: CGSize,
        zoom: CGFloat,
        contentInsets: EdgeInsets = EdgeInsets(),
        origin: CGPoint = .zero
    ) -> CGPoint {
        guard zoom > 0 else { return .zero }
        let availableWidth = max(0, viewport.width - contentInsets.leading - contentInsets.trailing)
        let availableHeight = max(0, viewport.height - contentInsets.top - contentInsets.bottom)
        return CGPoint(
            x: (contentOffset.x + contentInsets.leading + availableWidth / 2 - origin.x) / zoom,
            y: (contentOffset.y + contentInsets.top + availableHeight / 2 - origin.y) / zoom
        )
    }

    static func logicalCenter(visibleRect: CGRect, zoom: CGFloat, origin: CGPoint = .zero) -> CGPoint {
        guard zoom > 0 else { return .zero }
        return CGPoint(x: (visibleRect.midX - origin.x) / zoom, y: (visibleRect.midY - origin.y) / zoom)
    }

    /// A rolagem que põe `logicalCenter` no meio da área útil, dentro do alcance do `ScrollView`. `viewport` é o tamanho da área
    /// INTEIRA (`visibleRect.size`, a útil mais os recuos): passar o `containerSize`, que já é a útil, descontaria os recuos duas vezes.
    static func targetOffset(
        logicalCenter: CGPoint,
        zoom: CGFloat,
        viewport: CGSize,
        contentSize: CGSize,
        contentInsets: EdgeInsets = EdgeInsets(),
        origin: CGPoint = .zero
    ) -> CGPoint {
        guard zoom > 0 else { return .zero }
        let availableWidth = max(0, viewport.width - contentInsets.leading - contentInsets.trailing)
        let availableHeight = max(0, viewport.height - contentInsets.top - contentInsets.bottom)
        let proposed = CGPoint(
            x: origin.x + logicalCenter.x * zoom - contentInsets.leading - availableWidth / 2,
            y: origin.y + logicalCenter.y * zoom - contentInsets.top - availableHeight / 2
        )
        // ScrollGeometry reports offsets relative to the inset content. The
        // reachable interval therefore starts at the leading inset and ends
        // after the trailing inset, rather than assuming a zero-origin scroll.
        let minX = -contentInsets.leading
        let minY = -contentInsets.top
        let maxX = max(minX, contentSize.width - viewport.width + contentInsets.trailing)
        let maxY = max(minY, contentSize.height - viewport.height + contentInsets.bottom)
        return CGPoint(
            x: min(max(minX, proposed.x), maxX),
            y: min(max(minY, proposed.y), maxY)
        )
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
