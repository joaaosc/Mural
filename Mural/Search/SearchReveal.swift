import MuralKit
import MuralSearch
import SwiftUI

/// As contas de "levar o mural até um resultado da busca": que nível abrir e que ponto pôr no meio da janela. Ficam fora da
/// sessão, como funções puras, para serem testadas sem janela.
enum SearchReveal {
    /// Quanto o clique num resultado espera o mural ficar pronto (ler o pacote e restaurar o canvas). Um mural abre numa fração
    /// disso; passar do teto quer dizer que algo deu errado, e o mural fica onde abriu.
    static let readinessTimeout: Duration = .seconds(10)

    /// A trilha de pastas, da raiz para dentro, até o nível em que o cartão aparece; cartão solto no mural dá `[]`. Uma pasta
    /// segue a mesma regra (abre a pasta-mãe e marca a pasta): todo resultado aparece no lugar em que está guardado.
    static func path(to itemID: UUID, in board: Board) -> [Destination] {
        board.ancestors(of: itemID).reversed().map { .collection($0.id) }
    }

    /// O centro do cartão no mural. A posição é o canto de cima à esquerda, e o tamanho é o mesmo das contas do zoom
    /// (`CanvasZoom.geometry`), para o centro bater com o que está desenhado.
    static func logicalCenter(of item: BoardItem) -> CGPoint {
        let size = BoardLayout.size(of: item)
        return CGPoint(x: item.position.x + size.width / 2, y: item.position.y + size.height / 2)
    }

    static func logicalCenter(of freeText: BoardFreeText) -> CGPoint {
        let size = BoardLayout.size(of: freeText)
        return CGPoint(x: freeText.position.x + size.width / 2, y: freeText.position.y + size.height / 2)
    }

    /// O quadro do alvo no mural em pontos do mural (o canto de cima à esquerda e o tamanho do domínio).
    static func logicalFrame(of item: BoardItem) -> CGRect {
        let size = BoardLayout.size(of: item)
        return CGRect(x: item.position.x, y: item.position.y, width: size.width, height: size.height)
    }

    static func logicalFrame(of freeText: BoardFreeText) -> CGRect {
        let size = BoardLayout.size(of: freeText)
        return CGRect(x: freeText.position.x, y: freeText.position.y, width: size.width, height: size.height)
    }

    /// Onde o quadro `logical` (pontos do mural) fica na tela, em pontos da área INTEIRA do mural, com a faixa sob a barra e a lista
    /// (`CanvasScrollMetrics.visibleRect`): é onde o véu do foco de luz desenha. Posição no conteúdo ampliado = origem + ponto × zoom;
    /// a origem da área inteira é o canto de `visibleRect`. `nil` quando o quadro cai fora da área (rolagem ainda sem medida, alvo
    /// que o `ScrollView` não alcança): sem alvo à vista, o véu escureceria tudo sem destacar nada.
    static func spotlightFrame(of logical: CGRect, in metrics: CanvasScrollMetrics, zoom: CGFloat, origin: CGPoint) -> CGRect? {
        let frame = CGRect(
            x: origin.x + logical.minX * zoom - metrics.visibleRect.minX,
            y: origin.y + logical.minY * zoom - metrics.visibleRect.minY,
            width: logical.width * zoom, height: logical.height * zoom)
        let area = CGRect(origin: .zero, size: metrics.visibleRect.size)
        return frame.intersects(area) ? frame : nil
    }
}

extension BoardWindowSession {
    /// Espera a restauração do canvas terminar (`restorationPhase == .ready`). Antes dela a sessão ignora `setNavigation`, porque a
    /// posição gravada ainda está sendo aplicada; revelar cedo demais não abriria a pasta. `false` com a aba fechada, com a
    /// tarefa cancelada ou depois do teto.
    ///
    /// Consulta a fase a cada 50 ms em vez de observar a mudança: a espera é curta, só acontece depois de um clique e termina
    /// sozinha no cancelamento (`Task.sleep` lança o erro). Observar pediria uma continuação retomada uma única vez por três
    /// caminhos (mudança, teto e cancelamento), e retomar duas vezes derruba o app.
    func waitUntilReady(timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !isClosed {
            if restorationPhase == .ready { return true }
            guard ContinuousClock.now < deadline else { return false }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return false }
        }
        return false
    }

    /// Leva o mural ao resultado: abre o nível do cartão, marca o cartão e, no mural solto, o põe no meio da janela. Devolve
    /// `true` quando o cartão ficou dentro de uma pasta: lá quem rola é a `CollectionView`, que conhece a grade.
    @discardableResult
    func reveal(_ document: SearchDocument) -> Bool {
        // Antes do canvas pronto a navegação seria recusada: melhor não marcar nem rolar nada.
        guard document.boardID == boardID, restorationPhase == .ready, let model else { return false }
        switch document.id {
        case .board:
            return false
        case .item(_, let itemID):
            guard let item = model.item(id: itemID) else { return false }
            let target = SearchReveal.path(to: itemID, in: model.board)
            openRevealLevel(target)
            // `selectableItemIDs` sai de `path`, que acabou de mudar: a marcação vale já, sem esperar o próximo quadro.
            select([itemID])
            if target.isEmpty {
                centerCanvas(on: SearchReveal.logicalCenter(of: item))
                lightUp(itemID, at: SearchReveal.logicalFrame(of: item))
            }
            return !target.isEmpty
        case .diagram(_, let diagramID):
            guard let diagram = model.board.diagrams.first(where: { $0.id == diagramID }) else { return false }
            openRevealLevel([])
            // Rola até o diagrama e o acende, como nos textos livres.
            let frame =
                diagram.bounds.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
                ?? CGRect(x: diagram.position.x, y: diagram.position.y, width: 1, height: 1)
            centerCanvas(on: CGPoint(x: frame.midX, y: frame.midY))
            lightUp(diagramID, at: frame)
            return false
        case .freeText(_, let textID):
            // Texto livre só existe no mural solto e não tem marcação: basta voltar a ele e centralizar.
            guard let freeText = model.freeText(id: textID) else { return false }
            openRevealLevel([])
            centerCanvas(on: SearchReveal.logicalCenter(of: freeText))
            lightUp(textID, at: SearchReveal.logicalFrame(of: freeText))
            return false
        }
    }

    /// Abre o nível sem filtro, para o cartão não aparecer esmaecido. No mesmo nível e já sem filtro não chama `setNavigation`:
    /// ela renovaria a geração de navegação, e a pasta aberta deixaria de gravar a posição de leitura até ser reaberta.
    private func openRevealLevel(_ target: [Destination]) {
        if path != target || filter != nil { setNavigation(path: target, filter: nil) }
    }

    /// O foco de luz no alvo recém-centralizado. `centerCanvas` já deixou a geometria do controlador no lugar de chegada (a rolagem
    /// em si só acontece no próximo quadro), então a conta vale já. Sem quadro à vista não há foco.
    private func lightUp(_ id: UUID, at logical: CGRect) {
        guard
            let frame = SearchReveal.spotlightFrame(
                of: logical, in: zoom.metrics, zoom: zoom.zoom, origin: zoom.canvasOrigin)
        else { return }
        spotlight.start(target: id, frame: frame, reduceMotion: zoom.reduceMotion)
    }

    /// O mesmo caminho do clique no minimapa: o ponto no meio da área útil, no alcance do `ScrollView`, com o estado do mural já
    /// nesse lugar.
    private func centerCanvas(on point: CGPoint) {
        zoom.scroll(toCenter: point)
    }
}
