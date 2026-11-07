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

    /// O deslocamento do canvas que deixa `center` (ponto lógico do mural) no meio da área útil, `viewport` (sem os recuos).
    static func scrollOffset(
        centering center: CGPoint, zoom: CGFloat, viewport: CGSize, contentInsets: EdgeInsets, origin: CGPoint
    ) -> CGPoint {
        // O tamanho real do conteúdo é privado do controlador do zoom. Sem teto aqui, quem segura o fim é o próprio ScrollView,
        // que não rola além do conteúdo; o começo continua preso aos recuos.
        CanvasWorkspaceMath.targetOffset(
            logicalCenter: center, zoom: zoom,
            viewport: CanvasWorkspaceMath.visibleRect(contentOffset: .zero, viewport: viewport, contentInsets: contentInsets).size,
            contentSize: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
            contentInsets: contentInsets, origin: origin)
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
            if target.isEmpty { centerCanvas(on: SearchReveal.logicalCenter(of: item)) }
            return !target.isEmpty
        case .freeText(_, let textID):
            // Texto livre só existe no mural solto e não tem marcação: basta voltar a ele e centralizar.
            guard let freeText = model.freeText(id: textID) else { return false }
            openRevealLevel([])
            centerCanvas(on: SearchReveal.logicalCenter(of: freeText))
            return false
        }
    }

    /// Abre o nível sem filtro, para o cartão não aparecer esmaecido. No mesmo nível e já sem filtro não chama `setNavigation`:
    /// ela renovaria a geração de navegação, e a pasta aberta deixaria de gravar a posição de leitura até ser reaberta.
    private func openRevealLevel(_ target: [Destination]) {
        if path != target || filter != nil { setNavigation(path: target, filter: nil) }
    }

    private func centerCanvas(on point: CGPoint) {
        zoom.requestScroll(
            to: SearchReveal.scrollOffset(
                centering: point, zoom: zoom.zoom, viewport: zoom.viewport, contentInsets: zoom.contentInsets,
                origin: zoom.canvasOrigin))
    }
}
