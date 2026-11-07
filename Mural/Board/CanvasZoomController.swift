import MuralKit
import SwiftUI

/// Pedido unidirecional de rolagem. O `ScrollPosition` que recebe o pedido fica
/// como `@State` da view, evitando transformar cada atualização interna do
/// `ScrollView` numa mutação observável do controlador de zoom.
struct CanvasScrollRequest: Equatable {
    let id: UInt64
    let point: CGPoint
}

/// A área do mural que a janela mostra, para o minimapa, em pontos do mural (sem zoom nem folga).
///
/// `CanvasZoomController.visibleRect` fica fora da observação de propósito: rolar não pode redesenhar o canvas. Este objeto é a
/// ponte para o único lugar que precisa acompanhar a rolagem, o retângulo do minimapa; só ele lê `rect`. O controlador entrega
/// a área a cada mudança, mas ela só é publicada com o minimapa na tela (`isActive`) e quando muda de verdade (ao menos
/// `minimumChange` em alguma borda), então a rolagem lenta e o ruído de fração de ponto não geram atualização.
@MainActor
@Observable
final class MinimapViewport {
    /// Quanto uma borda precisa andar, em pontos do mural, para a área nova ser publicada. No minimapa a escala é de poucos
    /// centésimos, então 1 ponto do mural vira uma fração de ponto lá: ninguém vê a diferença.
    nonisolated static let minimumChange: CGFloat = 1

    /// A área visível publicada; `.zero` até a primeira.
    private(set) var rect: CGRect = .zero
    /// Verdadeiro enquanto o minimapa está na tela. Fora da observação: ninguém precisa redesenhar por isso.
    @ObservationIgnored private(set) var isActive = false
    /// A última área recebida, mesmo com o minimapa fora da tela: quem aparece depois já nasce no lugar certo.
    @ObservationIgnored private var latest: CGRect = .zero

    /// Chamado pelo controlador a cada mudança da área visível.
    func receive(_ visible: CGRect) {
        // Uma área vazia (janela ainda sem medida, zoom inválido) não vale como "a última": não apaga a anterior.
        guard !visible.isEmpty else { return }
        latest = visible
        guard isActive else { return }
        publish(visible)
    }

    /// O minimapa entrou na tela: passa a publicar, já com a área de agora.
    func activate() {
        isActive = true
        publish(latest)
    }

    func deactivate() {
        isActive = false
    }

    private func publish(_ visible: CGRect) {
        guard !visible.isEmpty, Self.differs(visible, from: rect) else { return }
        rect = visible
    }

    /// Se alguma das quatro bordas andou o mínimo que vale publicar.
    nonisolated static func differs(_ lhs: CGRect, from rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) >= minimumChange || abs(lhs.minY - rhs.minY) >= minimumChange
            || abs(lhs.maxX - rhs.maxX) >= minimumChange || abs(lhs.maxY - rhs.maxY) >= minimumChange
    }
}

/// Estado do zoom do mural, compartilhado entre a tela, o menu de zoom da barra da janela e o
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
    /// Falso enquanto uma página ou pasta está aberta por cima do mural: o menu de zoom da barra fica desabilitado.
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
    /// Retângulo visível em coordenadas do conteúdo, fornecido pelo ScrollGeometry: a área INTEIRA, com a faixa sob a barra da janela
    /// e sob a lista de murais (ver `CanvasWorkspaceMath`).
    @ObservationIgnored var visibleRect: CGRect = .zero {
        // Todo caminho que muda a área visível (a rolagem, o zoom, o ajustar à janela, o arrasto) passa por aqui.
        didSet { publishMinimapViewport() }
    }
    /// A área útil: o que a janela mostra sem a barra e a lista por cima. Centralizar, enquadrar, a pinça, o minimapa e o lugar de
    /// cartão novo usam esta; o recorte dos cartões usa a inteira, porque o que passa sob o vidro aparece refratado nele. Antes da
    /// primeira geometria, sai da rolagem e do tamanho da janela.
    var usableRect: CGRect {
        let visible = visibleRect.isEmpty ? wholeVisibleRect(at: scrollOffset) : visibleRect
        return CanvasWorkspaceMath.usableRect(visibleRect: visible, contentInsets: contentInsets)
    }
    /// A rolagem do começo do mural: a origem dos cartões no canto da área útil (abaixo da barra, à direita da lista).
    var startOffset: CGPoint {
        CGPoint(x: canvasOrigin.x - contentInsets.leading, y: canvasOrigin.y - contentInsets.top)
    }
    /// A área visível em pontos do mural, para o minimapa (ver `MinimapViewport`).
    let minimapViewport = MinimapViewport()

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
            requestScroll(to: startOffset)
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
            publishMinimapViewport()
        }
        return confirmedWorkspace()
    }

    /// Captura apenas o estado confirmado, usando o centro lógico da área útil.
    func confirmedWorkspace() -> CanvasWorkspaceState {
        let atStart = abs(scrollOffset.x - startOffset.x) <= 1 && abs(scrollOffset.y - startOffset.y) <= 1
        if configuredAtOrigin && atStart {
            return CanvasWorkspaceState(confirmedZoom: Double(zoom), anchor: .origin)
        }
        configuredAtOrigin = false
        let center = CanvasWorkspaceMath.logicalCenter(visibleRect: usableRect, zoom: zoom, origin: canvasOrigin)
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
            // `startLocation` mede no quadro do `ScrollView`, que começa no canto da área útil, não no da área inteira.
            let origin = usableRect.origin
            liveAnchor = CGPoint(x: origin.x + startLocation.x, y: origin.y + startLocation.y)
        }
        liveScale = CanvasZoom.rubberBanded(zoom * magnification, lowerBound: min(minimumZoom, zoom)) / zoom
        publishMinimapViewport()
    }

    func pinchEnded(magnification: CGFloat) {
        isPinching = false
        settle(to: zoom * magnification, centerContent: magnification < 1)
    }

    // MARK: Comandos

    func zoomIn() { zoom(to: (pendingTargetZoom ?? zoom) * CanvasZoom.step) }
    func zoomOut() { zoom(to: (pendingTargetZoom ?? zoom) / CanvasZoom.step, centerContent: true) }
    func actualSize() { zoom(to: 1) }

    /// Aplica um zoom escolhido no menu de zoom da barra, parado no centro da janela como o `actualSize`. Sem animação, e
    /// grava o estado do mural na hora.
    func setZoom(_ target: CGFloat) {
        if pendingTargetZoom != nil { _ = prepareToLeave() }
        let clamped = clampedZoom(target)
        guard abs(clamped - zoom) > 0.0005 else { return }
        liveAnchor = visibleCenter
        invalidatePendingSettle()
        commit(targetZoom: clamped, baseZoom: zoom, anchor: liveAnchor, generation: settleGeneration)
    }

    /// Mostra todos os cartões, a partir do canto superior esquerdo.
    func fitToWindow() {
        let target = contentGeometry?.fitting(in: viewport) ?? CanvasZoom.fitting(extent: contentExtent, in: viewport)
        let center = contentGeometry?.center ?? CGPoint(x: contentExtent.width / 2, y: contentExtent.height / 2)
        let offset = offsetCentering(CGPoint(x: canvasOrigin.x + center.x * target, y: canvasOrigin.y + center.y * target))
        invalidatePendingSettle()
        configuredAtOrigin = false
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) {
            zoom = target
            liveScale = 1
            liveTranslation = .zero
            scrollOffset = offset
            visibleRect = wholeVisibleRect(at: offset)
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

    /// Centro da área útil, em coordenadas do conteúdo ampliado.
    private var visibleCenter: CGPoint {
        let usable = usableRect
        return CGPoint(x: usable.midX, y: usable.midY)
    }

    /// A rolagem que põe `point` (coordenadas do conteúdo ampliado) no meio da área útil.
    private func offsetCentering(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - contentInsets.leading - viewport.width / 2, y: point.y - contentInsets.top - viewport.height / 2)
    }

    /// A área inteira depois de uma rolagem pedida por código, como a do `ScrollGeometry`, até a geometria real confirmar.
    private func wholeVisibleRect(at offset: CGPoint) -> CGRect {
        CanvasWorkspaceMath.visibleRect(contentOffset: offset, viewport: viewport, contentInsets: contentInsets)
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
            let targetOffset = offsetCentering(
                CGPoint(x: canvasOrigin.x + center.x * targetZoom, y: canvasOrigin.y + center.y * targetZoom))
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
                // Dentro da animação: o retângulo do minimapa assenta junto com o mural.
                self?.publishMinimapViewport()
            },
            { [weak self] in
                self?.commit(targetZoom: targetZoom, baseZoom: baseZoom, anchor: anchor, generation: generation)
            }
        )
    }

    /// Troca a escala visual pelo zoom real e compensa a rolagem, sem animação: o
    /// resultado na tela é idêntico ao último quadro da escala visual.
    private func commit(
        targetZoom: CGFloat, baseZoom: CGFloat, anchor: CGPoint, generation: Int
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
            visibleRect = wholeVisibleRect(at: offset)
            requestScroll(to: offset)
        }
        onWorkspaceChange?(confirmedWorkspace())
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
        // O alcance do `ScrollView`: do começo, com os recuos, até a borda do conteúdo encostar na da área inteira. `viewport` é a
        // área útil, então o fim desconta o recuo do começo, e não soma o do fim.
        let minX = -contentInsets.leading
        let minY = -contentInsets.top
        let maxX = max(minX, contentSize.width - viewport.width - contentInsets.leading)
        let maxY = max(minY, contentSize.height - viewport.height - contentInsets.top)
        let offset = CGPoint(
            x: min(max(start.x - translation.width, minX), maxX),
            y: min(max(start.y - translation.height, minY), maxY))
        scrollOffset = offset
        visibleRect = wholeVisibleRect(at: offset)
        configuredAtOrigin = false
        requestScroll(to: offset)
    }

    func requestScroll(to point: CGPoint) {
        scrollRequestID &+= 1
        scrollRequest = CanvasScrollRequest(id: scrollRequestID, point: point)
    }

    // MARK: Minimapa

    /// Leva o centro da janela a `center` (pontos do mural): o clique e o arrasto no minimapa. Sem animação (a rolagem do
    /// canvas nunca anima), então vale igual com Reduzir Movimento ligado.
    ///
    /// Como o arrasto da mão (`pan`), já mexe em `scrollOffset` e `visibleRect`: o retângulo do minimapa acompanha o ponteiro
    /// sem esperar a geometria do `ScrollView` voltar, que depois só confirma. Um pedido a menos de meio ponto do anterior
    /// (o ponteiro parado, o arrasto minúsculo) não repete a rolagem.
    func scroll(toCenter center: CGPoint) {
        guard viewport.width > 0, viewport.height > 0 else { return }
        if pendingTargetZoom != nil { _ = prepareToLeave() }
        let target = MinimapGeometry.scrollTarget(
            center: center, zoom: zoom, viewport: viewport, origin: canvasOrigin,
            contentSize: contentSize == .zero ? nil : contentSize)
        // A conta do minimapa é a do mural sem recuos: com eles, a área útil começa `leading, top` depois da rolagem.
        let offset = CGPoint(x: target.x - contentInsets.leading, y: target.y - contentInsets.top)
        guard abs(offset.x - scrollOffset.x) > 0.5 || abs(offset.y - scrollOffset.y) > 0.5 else { return }
        scrollOffset = offset
        visibleRect = wholeVisibleRect(at: offset)
        configuredAtOrigin = false
        requestScroll(to: offset)
    }

    /// Fim de um clique ou arrasto no minimapa: grava a posição nova no estado do mural, como o fim do arrasto da mão.
    func finishMinimapNavigation() {
        onWorkspaceChange?(confirmedWorkspace())
    }

    /// Entrega ao minimapa a área útil em pontos do mural (tira a folga e o zoom): o que se vê nítido, sem a faixa sob a barra e a
    /// lista. Durante a pinça e o assentamento vale a área que a escala visual mostra de fato: o retângulo acompanha o gesto em vez
    /// de saltar no fim. Fora deles, a conta é a mesma de sempre (escala 1), e a `didSet` de `visibleRect` nunca volta ao retângulo
    /// sem a escala no meio de uma pinça.
    private func publishMinimapViewport() {
        guard !visibleRect.isEmpty else { return }
        let visible = CanvasZoom.liveVisibleRect(usableRect, anchor: liveAnchor, scale: liveScale, translation: liveTranslation)
        let logical = CanvasRenderCulling.logicalVisibleRect(
            visible.offsetBy(dx: -canvasOrigin.x, dy: -canvasOrigin.y), zoom: zoom)
        minimapViewport.receive(logical)
    }

    private func invalidatePendingSettle() {
        settleGeneration &+= 1
        pendingTargetZoom = nil
        pendingTargetOffset = nil
    }
}
