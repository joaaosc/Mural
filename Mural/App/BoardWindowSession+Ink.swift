import Foundation
import MuralKit
import SwiftUI

/// Desenho à mão livre no mural: escolher a ferramenta e gravar ou apagar traços, sempre com desfazer.
extension BoardWindowSession {
    /// Desenhar vale no mural (não dentro de uma pasta nem na página de um cartão), com ele pronto e com permissão de edição.
    var canDraw: Bool {
        acceptsNewContent && path.isEmpty
    }

    /// Desenhar deixou de valer com a ferramenta ligada (a permissão de edição caiu, o mural passou a esperar o iCloud, a janela
    /// fechou): a ferramenta se desliga, para o mural não ficar com o ponteiro de desenho sem gravar nada.
    func deactivateInkIfDrawingUnavailable() {
        guard ink.isActive, !canDraw else { return }
        ink.deactivate()
    }

    /// Liga uma ferramenta de desenho. Desliga o modo de marcar cartões: os dois disputariam o mesmo clique.
    func selectInkTool(_ tool: InkTool) {
        guard canDraw else { return }
        clearSelection()
        ink.select(tool)
    }

    /// Liga uma forma (linha, seta, retângulo, elipse, curva), como `selectInkTool(_:)`.
    func selectInkShape(_ shape: InkShapes.Kind) {
        guard canDraw else { return }
        clearSelection()
        ink.select(shape)
    }

    /// Liga o apagador, como `selectInkTool(_:)`.
    func selectEraser() {
        guard canDraw else { return }
        clearSelection()
        ink.selectEraser()
    }

    /// Grava um traço desenhado; desfazer o tira, refazer o devolve.
    func addStroke(_ stroke: InkStroke) {
        guard canDraw, let model, model.addStroke(stroke) else { return }
        recordCreation("Desenhar", strokes: [stroke.id])
        captureBoardIfNeeded()
    }

    /// Grava no mural a forma concluída das alças (Return, outra forma, outra ferramenta, Esc, sair do mural…). Não exige
    /// `canDraw`: ao abrir uma pasta a ferramenta se desliga já com o caminho novo, e a forma desenhada no mural ainda deve
    /// entrar nele. A entrada "Desenhar" ela já tem desde que foi solta (`registerShapeCreation`); sem ela (não havia desfazer
    /// naquela hora), a criação entra agora. Sessão fechada, mural só para ver ou cheio: a forma some sem gravar nada e sem
    /// deixar entrada no desfazer.
    func commitShape(_ stroke: InkStroke) {
        guard canEdit, let model, model.addStroke(stroke) else {
            forgetShapeCreation(stroke.id)
            return
        }
        if !hasShapeCreationEntry(stroke.id) { recordCreation("Desenhar", strokes: [stroke.id]) }
        captureBoardIfNeeded()
    }

    /// O que Return fez com a forma nas alças.
    enum PendingReturnOutcome {
        /// A curva ganhou um trecho novo.
        case continued
        /// A forma foi concluída (outras formas, ou a curva no teto de trechos).
        case committed
        /// A curva não tinha espaço à vista para o trecho novo e foi concluída.
        case committedWithoutRoom
    }

    /// Return com uma forma nas alças. A curva ganha um trecho novo a partir da ponta final (`InkToolbox.continuePendingCurve`),
    /// com a ponta nova na parte do mural que a janela mostra sem nada por cima: a barra da janela, a barra de criar cartões e o
    /// aviso de vidro acima dela ficam de fora, e uma margem deixa a alça inteira à vista. O trecho é comprido o bastante na
    /// tela para as alças dele darem para pegar em qualquer zoom. As outras formas, e a curva no teto de trechos, são
    /// concluídas; a curva sem espaço também, e quem chamou avisa o VoiceOver.
    @discardableResult
    func continueOrCommitPendingShape() -> PendingReturnOutcome {
        let scale = max(zoom.zoom, 0.01)
        let shown = zoom.visibleRect
        let insets = zoom.contentInsets
        let margin = 2 * InkInputLayer.handleReach
        let bottomBars = (acceptsNewContent ? MinimapOverlay.creationBarClearance : 0) + InkStatusHint.reservedHeight
        // Em pontos do mural, como o minimapa: sem a folga antes da origem e sem o zoom. Sem medida (a janela ainda não
        // apareceu), a área fica de fora e só valem os limites do mural.
        func area(left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat) -> BoardRect? {
            let width = (shown.width - insets.leading - insets.trailing - left - right) / scale
            let height = (shown.height - insets.top - insets.bottom - top - bottom) / scale
            guard width > 0, height > 0 else { return nil }
            return BoardRect(
                x: (shown.minX + insets.leading + left - zoom.canvasOrigin.x) / scale,
                y: (shown.minY + insets.top + top - zoom.canvasOrigin.y) / scale, width: width, height: height)
        }
        // "À vista" é a área cheia; o encaixe da ponta nova é na reduzida.
        let visible = area(left: 0, top: 0, right: 0, bottom: 0)
        let fitting = area(left: margin, top: margin, right: margin, bottom: margin + bottomBars)
        let couldContinue = ink.canContinuePendingCurve
        if ink.continuePendingCurve(
            minimumLength: InkInputLayer.curveContinuationMinimum / scale, visible: visible, fitting: fitting)
        {
            return .continued
        }
        ink.commitPendingShape()
        return couldContinue ? .committedWithoutRoom : .committed
    }

    /// Apaga os traços de uma passada do apagador numa entrada só de desfazer, que os devolve no mesmo lugar da pilha.
    func removeStrokes(_ ids: Set<UUID>) {
        guard canDraw, let model, !ids.isEmpty,
            recordUndo("Apagar Traços", strokes: ids, { model.removeStrokes(ids: ids) })
        else { return }
        captureBoardIfNeeded()
    }

    /// Mural tem tinta para limpar (ou uma forma nas alças), e desenhar vale agora.
    var canClearInk: Bool {
        canDraw && (!(model?.board.ink.isEmpty ?? true) || ink.hasPendingShape)
    }

    /// Apaga toda a tinta do mural (Desenhar › Limpar Desenhos…, depois da confirmação); desfazer devolve tudo. A forma nas
    /// alças é concluída antes e sai com o resto.
    func clearInk() {
        ink.commitPendingShape()
        guard canClearInk, let model else { return }
        let ids = Set(model.board.ink.map(\.id))
        guard recordUndo("Limpar Desenhos", strokes: ids, { model.clearInk() }) else { return }
        captureBoardIfNeeded()
    }
}
