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
/// ponte para os dois lugares que precisam acompanhar a rolagem: o retângulo do minimapa e a decisão do `MinimapOverlay` de
/// mostrá-lo (um corpo mínimo); só eles leem `rect`. O controlador entrega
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
    /// A área útil do mural (`metrics.containerSize`), observada: o mínimo de zoom e o minimapa dependem dela. Só é atribuída
    /// quando muda de fato.
    private(set) var viewport: CGSize = .zero
    /// Área ocupada pelos cartões, sem zoom.
    var contentExtent: CGSize = .zero
    var contentGeometry: CanvasZoom.ContentGeometry?
    let canvasOrigin = CanvasZoom.origin
    /// A geometria do mural: a última que o `ScrollView` relatou ou, depois de uma rolagem pedida por código, a de onde ele vai
    /// parar. É o único estado de rolagem guardado; fica fora da observação para rolar não redesenhar o canvas.
    @ObservationIgnored private(set) var metrics = CanvasScrollMetrics(contentOffset: .zero, containerSize: .zero, contentSize: .zero) {
        didSet {
            syncViewport()
            // Todo caminho que muda a área visível (a rolagem, o zoom, o ajustar à janela, o arrasto) passa por aqui.
            publishMinimapViewport()
        }
    }
    /// Verdadeiro enquanto a barra lateral anima (`SidebarViewportHold`): a área útil muda a cada quadro, e `viewport` fica
    /// parado até o fim, quando assenta uma vez. As contas internas usam `metrics`, que continua em dia.
    @ObservationIgnored var holdsViewport = false {
        didSet { syncViewport() }
    }
    /// A área inteira, com a faixa sob a barra da janela e a lista de murais: o recorte dos cartões usa esta, porque o que passa
    /// sob o vidro aparece refratado nele.
    var visibleRect: CGRect { metrics.visibleRect }
    /// A área útil, que a janela mostra sem nada por cima: centralizar, enquadrar, a pinça, o minimapa e o lugar de cartão novo.
    var usableRect: CGRect { metrics.usableRect }
    var scrollOffset: CGPoint { metrics.contentOffset }
    /// A área visível em pontos do mural, para o minimapa (ver `MinimapViewport`).
    let minimapViewport = MinimapViewport()

    @ObservationIgnored private var panStart: CGPoint?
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

    /// Copia a geometria real do ScrollView. Chamado a cada quadro de rolagem; a mesma de antes (a que uma rolagem por código já
    /// previu, por exemplo) não muda nada.
    func apply(_ metrics: CanvasScrollMetrics) {
        guard metrics != self.metrics else { return }
        self.metrics = metrics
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
            // Só o pedido: a geometria guardada ainda é a da apresentação anterior, talvez de outro zoom, e o minimapa espera a
            // próxima medida real (ver `MinimapControllerTests`).
            requestScroll(to: metrics.startOffset(origin: canvasOrigin))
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
        let start = metrics.startOffset(origin: canvasOrigin)
        let atStart = abs(scrollOffset.x - start.x) <= 1 && abs(scrollOffset.y - start.y) <= 1
        if configuredAtOrigin && atStart {
            return CanvasWorkspaceState(confirmedZoom: Double(zoom), anchor: .origin)
        }
        configuredAtOrigin = false
        let center = CanvasWorkspaceMath.logicalCenter(of: metrics, zoom: zoom, origin: canvasOrigin)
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
        guard magnification.isFinite, magnification > 0 else { return }
        if !isPinching {
            if pendingTargetZoom != nil { _ = prepareToLeave() }
            isPinching = true
            invalidatePendingSettle()
            liveAnchor = metrics.contentPoint(atLocal: startLocation)
        }
        liveScale = CanvasZoom.rubberBanded(zoom * magnification, lowerBound: min(minimumZoom, zoom)) / zoom
        publishMinimapViewport()
    }

    func pinchEnded(magnification: CGFloat) {
        guard magnification.isFinite, magnification > 0 else {
            cancelPinchIfActive()
            return
        }
        isPinching = false
        settle(to: zoom * magnification, centerContent: magnification < 1)
    }

    /// Encerra uma pinça cancelada pelo sistema sem `onEnded`, devolvendo a escala visual ao zoom confirmado.
    func cancelPinchIfActive() {
        guard isPinching else { return }
        isPinching = false
        liveScale = 1
        publishMinimapViewport()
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
        // A área de agora, mesmo com `viewport` parado durante a animação da barra lateral.
        let area = metrics.containerSize
        let target = contentGeometry?.fitting(in: area) ?? CanvasZoom.fitting(extent: contentExtent, in: area)
        let center = contentGeometry?.center ?? CGPoint(x: contentExtent.width / 2, y: contentExtent.height / 2)
        // No alcance do zoom novo: o fim da animação é o lugar onde o `ScrollView` vai parar.
        let fitted = metrics.zoomed(by: target / zoom)
        let offset = CanvasWorkspaceMath.targetOffset(centering: center, zoom: target, origin: canvasOrigin, in: fitted)
        invalidatePendingSettle()
        configuredAtOrigin = false
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) {
            zoom = target
            liveScale = 1
            liveTranslation = .zero
            metrics = fitted.scrolled(to: offset)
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
        CGPoint(x: usableRect.midX, y: usableRect.midY)
    }

    /// A rolagem que mantém `anchor` (coordenadas do conteúdo ampliado) parado na tela quando o zoom é multiplicado por `scale`.
    private func anchoredOffset(keeping anchor: CGPoint, scale: CGFloat) -> CGPoint {
        CanvasZoom.offset(
            keeping: CGPoint(x: anchor.x - canvasOrigin.x, y: anchor.y - canvasOrigin.y), from: scrollOffset, scale: scale)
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
        // Onde o `ScrollView` vai parar: a âncora parada (ou, ao afastar com `centerContent`, os cartões no meio da área útil), no
        // alcance do zoom novo. O que o alcance tira da rolagem vira deslocamento da escala visual, e o último quadro dela é o do
        // zoom real, sem salto.
        let settled = metrics.zoomed(by: scale)
        let anchored = anchoredOffset(keeping: anchor, scale: scale)
        var target = settled.clamped(anchored)
        pendingTargetOffset = nil
        if centerContent, let center = contentGeometry?.center, targetZoom < baseZoom {
            target = CanvasWorkspaceMath.targetOffset(centering: center, zoom: targetZoom, origin: canvasOrigin, in: settled)
            pendingTargetOffset = target
        }
        let translation = CGSize(width: anchored.x - target.x, height: anchored.y - target.y)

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
        let committed = metrics.zoomed(by: scale)
        let offset = pendingTargetOffset ?? committed.clamped(anchoredOffset(keeping: anchor, scale: scale))
        var transaction = Transaction()
        transaction.disablesAnimations = true
        transaction.scrollContentOffsetAdjustmentBehavior = .disabled
        withTransaction(transaction) {
            zoom = targetZoom
            liveScale = 1
            liveTranslation = .zero
            pendingTargetZoom = nil
            pendingTargetOffset = nil
            metrics = committed.scrolled(to: offset)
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
        let offset = metrics.clamped(CGPoint(x: start.x - translation.width, y: start.y - translation.height))
        metrics = metrics.scrolled(to: offset)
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
    /// Como o arrasto da mão (`pan`), já muda a geometria guardada: o retângulo do minimapa acompanha o ponteiro sem esperar a
    /// geometria do `ScrollView` voltar, que depois só confirma. Um pedido a menos de meio ponto do anterior (o ponteiro parado, o
    /// arrasto minúsculo) não repete a rolagem. É também o caminho do revelar da busca.
    func scroll(toCenter center: CGPoint) {
        guard metrics.containerSize.width > 0, metrics.containerSize.height > 0 else { return }
        if pendingTargetZoom != nil { _ = prepareToLeave() }
        let offset = CanvasWorkspaceMath.targetOffset(centering: center, zoom: zoom, origin: canvasOrigin, in: metrics)
        guard abs(offset.x - scrollOffset.x) > 0.5 || abs(offset.y - scrollOffset.y) > 0.5 else { return }
        metrics = metrics.scrolled(to: offset)
        configuredAtOrigin = false
        requestScroll(to: offset)
    }

    /// Fim de um clique ou arrasto no minimapa: grava a posição nova no estado do mural, como o fim do arrasto da mão.
    func finishMinimapNavigation() {
        onWorkspaceChange?(confirmedWorkspace())
    }

    /// Entrega ao minimapa a área útil em pontos do mural (tira a folga e o zoom): o que se vê nítido, sem a faixa sob a barra e a
    /// lista. Durante a pinça e o assentamento vale a área que a escala visual mostra de fato: o retângulo acompanha o gesto em vez
    /// de saltar no fim. Fora deles, a conta é a mesma de sempre (escala 1), e a `didSet` de `metrics` nunca volta ao retângulo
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

    /// Só atribui quando muda de fato, e nunca durante a animação da barra lateral.
    private func syncViewport() {
        guard !holdsViewport, viewport != metrics.containerSize else { return }
        viewport = metrics.containerSize
    }
}

/// Segura a área útil observada do mural (`CanvasZoomController.viewport`) enquanto a barra lateral anima e a assenta no fim.
///
/// A barra muda a largura útil a cada quadro; cada `viewport` novo refazia quem o observa (o menu de zoom da barra da janela,
/// que remonta o menu inteiro, e o minimapa). Fica num modificador próprio para só ele ler o ambiente: o corpo do mural não é
/// reavaliado quando a animação começa e termina. O recorte dos cartões e o retângulo do minimapa não dependem disto.
struct SidebarViewportHold: ViewModifier {
    let zoom: CanvasZoomController
    @Environment(\.isSidebarTransitioning) private var isSidebarTransitioning

    func body(content: Content) -> some View {
        content
            .onChange(of: isSidebarTransitioning, initial: true) { _, transitioning in zoom.holdsViewport = transitioning }
            // O mural sai da árvore no meio da animação (troca de aba): sem isto a trava ficaria presa até ele voltar.
            .onDisappear { zoom.holdsViewport = false }
    }
}
