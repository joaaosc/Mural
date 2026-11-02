import MuralKit
import SwiftUI

/// Pedido unidirecional de rolagem. O `ScrollPosition` que recebe o pedido fica
/// como `@State` da view, evitando transformar cada atualização interna do
/// `ScrollView` numa mutação observável do controlador de zoom.
struct CanvasScrollRequest: Equatable {
    let id: UInt64
    let point: CGPoint
}

/// Estado do zoom do mural, compartilhado entre a tela, o slider da barra da janela e o
/// menu Visualizar (via `focusedSceneValue`).
///
/// Durante a pinça só muda `liveScale`, uma escala visual ancorada no ponto entre os
/// dedos; ao soltar, a escala assenta e o zoom real é aplicado uma vez, junto com a
/// rolagem que mantém o mesmo ponto parado na tela.
@MainActor
@Observable
final class CanvasZoomController {
    typealias AnimationRunner = (_ changes: () -> Void, _ completion: @escaping () -> Void) -> Void

    /// Zoom aplicado ao layout do mural.
    private(set) var zoom: CGFloat = 1
    /// Escala visual extra, só durante a pinça e o assentamento.
    private(set) var liveScale: CGFloat = 1
    private(set) var liveTranslation: CGSize = .zero
    /// Ponto que fica parado durante a escala visual, em coordenadas do conteúdo ampliado.
    private(set) var liveAnchor: CGPoint = .zero
    private(set) var scrollRequest: CanvasScrollRequest?
    /// Falso enquanto uma página ou pasta está aberta por cima do mural: o slider da barra fica desabilitado.
    var isInteractive = true
    /// Tamanho visível do mural.
    var viewport: CGSize = .zero
    /// Área ocupada pelos cartões, sem zoom.
    var contentExtent: CGSize = .zero
    var contentGeometry: CanvasZoom.ContentGeometry?
    let canvasOrigin = CanvasZoom.origin
    @ObservationIgnored private var lastMetrics: CanvasScrollMetrics?
    @ObservationIgnored private var contentSize: CGSize = .zero
    @ObservationIgnored private var panStart: CGPoint?
    /// Insets reais reportados pela geometria do ScrollView. Só entra em cálculos; fora
    /// da observação para não notificar a cada quadro de rolagem.
    @ObservationIgnored var contentInsets: EdgeInsets = EdgeInsets()
    /// Retângulo visível em coordenadas do conteúdo, fornecido pelo ScrollGeometry.
    @ObservationIgnored var visibleRect: CGRect = .zero

    /// Lido a cada rolagem; não precisa redesenhar nada, por isso fica fora da observação.
    @ObservationIgnored var scrollOffset: CGPoint = .zero
    @ObservationIgnored var reduceMotion = false
    @ObservationIgnored private var isPinching = false
    @ObservationIgnored private var settleGeneration = 0
    @ObservationIgnored private var pendingTargetZoom: CGFloat?
    @ObservationIgnored private var pendingTargetOffset: CGPoint?
    @ObservationIgnored private var configuredAtOrigin = false
    @ObservationIgnored private var scrollRequestID: UInt64 = 0
    @ObservationIgnored private let runSettleAnimation: AnimationRunner
    @ObservationIgnored var onWorkspaceChange: ((CanvasWorkspaceState) -> Void)?

    init(
        animationRunner: @escaping AnimationRunner = { changes, completion in
            withAnimation(.smooth(duration: 0.25)) {
                changes()
            } completion: {
                completion()
            }
        }
    ) {
        runSettleAnimation = animationRunner
    }

    /// Zoom que o usuário vê agora, incluindo a pinça em andamento.
    var displayedZoom: CGFloat { zoom * liveScale }

    /// Menor zoom que a pessoa pode escolher agora. Acompanha o conteúdo e a janela (lê `contentGeometry` e `viewport`,
    /// ambos observados), então muda sozinho quando um deles muda.
    var minimumZoom: CGFloat { CanvasZoom.minimumZoom(geometry: contentGeometry, viewport: viewport) }

    /// O valor que o slider da barra mostra: o zoom atual limitado à faixa dele. Com o zoom salvo abaixo do mínimo, o botão
    /// fica preso na ponta esquerda (o número ao lado continua mostrando `displayedZoom`).
    var sliderZoom: CGFloat { min(max(displayedZoom, minimumZoom), CanvasZoom.range.upperBound) }

    /// Mantém o alvo entre o mínimo e o máximo. Um zoom já abaixo do mínimo (mural que acabou de ganhar cartões, janela
    /// que cresceu) não sobe sozinho: o piso nunca fica acima do zoom atual, só impede afastar mais.
    private func clampedZoom(_ value: CGFloat) -> CGFloat {
        min(max(value, min(minimumZoom, zoom)), CanvasZoom.range.upperBound)
    }

    /// Copia a geometria real do ScrollView. Chamado a cada quadro de rolagem: o tamanho
    /// do viewport (observado pelo canvas) só é atribuído quando muda de fato.
    func apply(_ metrics: CanvasScrollMetrics) {
        guard metrics != lastMetrics else { return }
        lastMetrics = metrics
        if viewport != metrics.containerSize { viewport = metrics.containerSize }
        contentSize = metrics.contentSize
        scrollOffset = metrics.contentOffset
        contentInsets = metrics.contentInsets
        visibleRect = metrics.visibleRect
    }

    /// Configura a escala confirmada e a âncora persistida de uma sessão.
    /// Quando não há centro salvo, pode usar uma âncora inicial baseada no conteúdo.
    func configure(workspace: CanvasWorkspaceState, fallbackAnchor: CGPoint? = nil) {
        invalidatePendingSettle()
        zoom = CanvasZoom.clamped(CGFloat(workspace.confirmedZoom))
        liveScale = 1
        liveTranslation = .zero
        configuredAtOrigin = workspace.isAtOrigin
        if let center = workspace.logicalCenter {
            liveAnchor = CGPoint(x: center.x, y: center.y)
        } else if let fallbackAnchor {
            liveAnchor = fallbackAnchor
        } else {
            liveAnchor = .zero
            requestScroll(to: canvasOrigin)
        }
    }

    /// Consolida o alvo aceito antes de uma janela ser fechada. Nunca publica a escala visual.
    @discardableResult
    func prepareToLeave() -> CanvasWorkspaceState {
        let target = pendingTargetZoom ?? zoom
        if pendingTargetZoom != nil {
            let generation = settleGeneration
            commit(targetZoom: target, baseZoom: zoom, anchor: liveAnchor, generation: generation)
            invalidatePendingSettle()
        } else {
            liveScale = 1
        }
        return confirmedWorkspace()
    }

    /// Captura apenas o estado confirmado, usando o centro lógico visível.
    func confirmedWorkspace(contentInsets: EdgeInsets? = nil) -> CanvasWorkspaceState {
        let insets = contentInsets ?? self.contentInsets
        let atLeading = abs(scrollOffset.x - canvasOrigin.x + insets.leading) <= 1 && abs(scrollOffset.y - canvasOrigin.y + insets.top) <= 1
        if configuredAtOrigin && atLeading {
            return CanvasWorkspaceState(confirmedZoom: Double(zoom), anchor: .origin)
        }
        configuredAtOrigin = false
        let center: CGPoint
        if !visibleRect.isEmpty {
            center = CanvasWorkspaceMath.logicalCenter(visibleRect: visibleRect, zoom: zoom, origin: canvasOrigin)
        } else {
            center = CanvasWorkspaceMath.logicalCenter(
                contentOffset: scrollOffset,
                viewport: viewport,
                zoom: zoom,
                contentInsets: insets, origin: canvasOrigin)
        }
        if center == .zero && scrollOffset == .zero {
            return CanvasWorkspaceState(confirmedZoom: Double(zoom), anchor: .origin)
        }
        return CanvasWorkspaceState(
            confirmedZoom: Double(zoom),
            anchor: .logicalCenter(BoardPoint(x: center.x, y: center.y))
        )
    }

    // MARK: Pinça

    func pinchChanged(magnification: CGFloat, startLocation: CGPoint) {
        if !isPinching {
            if pendingTargetZoom != nil { _ = prepareToLeave() }
            isPinching = true
            invalidatePendingSettle()
            let origin = visibleRect.isEmpty ? scrollOffset : visibleRect.origin
            liveAnchor = CGPoint(x: origin.x + startLocation.x, y: origin.y + startLocation.y)
        }
        liveScale = CanvasZoom.rubberBanded(zoom * magnification, lowerBound: min(minimumZoom, zoom)) / zoom
    }

    func pinchEnded(magnification: CGFloat) {
        isPinching = false
        settle(to: zoom * magnification, centerContent: magnification < 1)
    }

    // MARK: Comandos

    func zoomIn() { zoom(to: (pendingTargetZoom ?? zoom) * CanvasZoom.step) }
    func zoomOut() { zoom(to: (pendingTargetZoom ?? zoom) / CanvasZoom.step, centerContent: true) }
    func actualSize() { zoom(to: 1) }

    /// Aplica um zoom escolhido no slider da barra, parado no centro da janela como o `actualSize`. Sem animação: o
    /// slider já chega por pequenos passos, e animar cada um deixaria o mural atrás do polegar.
    ///
    /// - Parameter publishes: com `false`, o zoom vai ao canvas mas nada é gravado no estado do mural (o arrasto do slider
    ///   chama isso dezenas de vezes); quem passa `false` termina com `endZoomAdjustment()`, como a pinça só grava ao soltar.
    func setZoom(_ target: CGFloat, publishes: Bool = true) {
        if pendingTargetZoom != nil { _ = prepareToLeave() }
        let clamped = clampedZoom(target)
        guard abs(clamped - zoom) > 0.0005 else { return }
        liveAnchor = visibleCenter
        invalidatePendingSettle()
        commit(targetZoom: clamped, baseZoom: zoom, anchor: liveAnchor, generation: settleGeneration, publishes: publishes)
    }

    /// Fim do arrasto do slider: grava o zoom e a posição que ficaram.
    func endZoomAdjustment() {
        onWorkspaceChange?(confirmedWorkspace())
    }

    /// Mostra todos os cartões, a partir do canto superior esquerdo.
    func fitToWindow() {
        let target = contentGeometry?.fitting(in: viewport) ?? CanvasZoom.fitting(extent: contentExtent, in: viewport)
        let center = contentGeometry?.center ?? CGPoint(x: contentExtent.width / 2, y: contentExtent.height / 2)
        let offset = CGPoint(
            x: canvasOrigin.x + center.x * target - viewport.width / 2,
            y: canvasOrigin.y + center.y * target - viewport.height / 2)
        invalidatePendingSettle()
        configuredAtOrigin = false
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) {
            zoom = target
            liveScale = 1
            liveTranslation = .zero
            scrollOffset = offset
            visibleRect = CGRect(origin: offset, size: viewport)
            requestScroll(to: offset)
        }
        onWorkspaceChange?(confirmedWorkspace())
    }

    // MARK: Interno

    /// Aproxima ou afasta mantendo parado o centro da janela.
    private func zoom(to target: CGFloat, centerContent: Bool = false) {
        if pendingTargetZoom != nil { _ = prepareToLeave() }
        liveAnchor = visibleCenter
        settle(to: target, centerContent: centerContent)
    }

    /// Centro do que a janela mostra, em coordenadas do conteúdo ampliado.
    private var visibleCenter: CGPoint {
        if visibleRect.isEmpty {
            return CGPoint(x: scrollOffset.x + viewport.width / 2, y: scrollOffset.y + viewport.height / 2)
        }
        return CGPoint(x: visibleRect.midX, y: visibleRect.midY)
    }

    /// Anima a escala visual até o alvo absoluto e depois aplica o zoom real de uma vez.
    private func settle(to targetZoom: CGFloat, centerContent: Bool = false) {
        let targetZoom = clampedZoom(targetZoom)
        let generation = settleGeneration &+ 1
        settleGeneration = generation
        pendingTargetZoom = targetZoom
        let baseZoom = zoom
        let scale = targetZoom / baseZoom
        let anchor = liveAnchor
        var translation = CGSize.zero
        pendingTargetOffset = nil
        if centerContent, let center = contentGeometry?.center, targetZoom < baseZoom {
            let targetOffset = CGPoint(
                x: canvasOrigin.x + center.x * targetZoom - viewport.width / 2,
                y: canvasOrigin.y + center.y * targetZoom - viewport.height / 2)
            let adjustedAnchor = CGPoint(x: anchor.x - canvasOrigin.x, y: anchor.y - canvasOrigin.y)
            let anchoredOffset = CanvasZoom.offset(keeping: adjustedAnchor, from: scrollOffset, scale: scale)
            translation = CGSize(width: anchoredOffset.x - targetOffset.x, height: anchoredOffset.y - targetOffset.y)
            pendingTargetOffset = targetOffset
        }

        guard !reduceMotion else {
            commit(targetZoom: targetZoom, baseZoom: baseZoom, anchor: anchor, generation: generation)
            return
        }
        runSettleAnimation(
            { [weak self] in
                self?.liveScale = scale
                self?.liveTranslation = translation
            },
            { [weak self] in
                self?.commit(targetZoom: targetZoom, baseZoom: baseZoom, anchor: anchor, generation: generation)
            }
        )
    }

    /// Troca a escala visual pelo zoom real e compensa a rolagem, sem animação: o
    /// resultado na tela é idêntico ao último quadro da escala visual.
    private func commit(
        targetZoom: CGFloat, baseZoom: CGFloat, anchor: CGPoint, generation: Int, publishes: Bool = true
    ) {
        guard settleGeneration == generation else { return }
        let targetZoom = clampedZoom(targetZoom)
        let scale = targetZoom / baseZoom
        let adjustedAnchor = CGPoint(x: anchor.x - canvasOrigin.x, y: anchor.y - canvasOrigin.y)
        let offset = pendingTargetOffset ?? CanvasZoom.offset(keeping: adjustedAnchor, from: scrollOffset, scale: scale)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        transaction.scrollContentOffsetAdjustmentBehavior = .disabled
        withTransaction(transaction) {
            zoom = targetZoom
            liveScale = 1
            liveTranslation = .zero
            pendingTargetZoom = nil
            pendingTargetOffset = nil
            scrollOffset = offset
            visibleRect = CGRect(origin: offset, size: viewport)
            requestScroll(to: offset)
        }
        if publishes { onWorkspaceChange?(confirmedWorkspace()) }
    }

    func pan(_ translation: CGSize?) {
        guard let translation else {
            if panStart != nil { onWorkspaceChange?(confirmedWorkspace()) }
            panStart = nil
            return
        }
        if panStart == nil {
            if pendingTargetZoom != nil { _ = prepareToLeave() }
            panStart = scrollOffset
        }
        guard let start = panStart else { return }
        let minX = -contentInsets.leading
        let minY = -contentInsets.top
        let maxX = max(minX, contentSize.width - viewport.width + contentInsets.trailing)
        let maxY = max(minY, contentSize.height - viewport.height + contentInsets.bottom)
        let offset = CGPoint(
            x: min(max(start.x - translation.width, minX), maxX),
            y: min(max(start.y - translation.height, minY), maxY))
        scrollOffset = offset
        visibleRect = CGRect(origin: offset, size: viewport)
        configuredAtOrigin = false
        requestScroll(to: offset)
    }

    func requestScroll(to point: CGPoint) {
        scrollRequestID &+= 1
        scrollRequest = CanvasScrollRequest(id: scrollRequestID, point: point)
    }

    private func invalidatePendingSettle() {
        settleGeneration &+= 1
        pendingTargetZoom = nil
        pendingTargetOffset = nil
    }
}
