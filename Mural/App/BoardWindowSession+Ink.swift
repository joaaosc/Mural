import Foundation
import MuralKit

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

    /// Apaga os traços de uma passada do apagador numa entrada só de desfazer, que os devolve no mesmo lugar da pilha.
    func removeStrokes(_ ids: Set<UUID>) {
        guard canDraw, let model, !ids.isEmpty,
            recordUndo("Apagar Traços", strokes: ids, { model.removeStrokes(ids: ids) })
        else { return }
        captureBoardIfNeeded()
    }

    /// Mural tem tinta para limpar, e desenhar vale agora.
    var canClearInk: Bool {
        canDraw && !(model?.board.ink.isEmpty ?? true)
    }

    /// Apaga toda a tinta do mural (Desenhar › Limpar Desenhos…, depois da confirmação); desfazer devolve tudo.
    func clearInk() {
        guard canClearInk, let model else { return }
        let ids = Set(model.board.ink.map(\.id))
        guard recordUndo("Limpar Desenhos", strokes: ids, { model.clearInk() }) else { return }
        captureBoardIfNeeded()
    }
}
