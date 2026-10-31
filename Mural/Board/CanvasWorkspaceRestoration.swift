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

    /// O mural reserva uma janela de folga antes e depois do conteúdo, e essa folga vem do tamanho da janela, que o layout só recebe
    /// no passe seguinte ao da primeira medida. Antes disso a rolagem é limitada por uma área menor: um pedido de posição para no
    /// meio do caminho e os cartões ficam fora de vista. Com a folga, a área tem ao menos três janelas de cada lado.
    var includesCanvasPadding: Bool {
        contentSize.width + 1 >= containerSize.width * 3 && contentSize.height + 1 >= containerSize.height * 3
    }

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
        self.visibleRect = visibleRect ?? CGRect(origin: contentOffset, size: containerSize)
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
enum CanvasWorkspaceMath {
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
