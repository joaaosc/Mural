import Foundation
import MuralKit

/// Ligações entre cartões no mural: ligar, apagar, inverter e mudar a ponta ou a cor, sempre com desfazer.
///
/// As regras (cartões diferentes, uma ligação por sentido de cada par, teto) ficam no domínio (`BoardModel.addConnector(from:to:)`); aqui só entra o
/// que é da janela: o nome no menu Editar, a ligação marcada e a gravação.
extension BoardWindowSession {
    /// Ligar cartões vale onde as ligações aparecem: no mural solto (não dentro de uma pasta nem na página de um cartão), com ele
    /// pronto e com permissão de edição. É a mesma condição de desenhar, porque a ferramenta de ligar fica no menu Desenhar.
    var canConnect: Bool {
        acceptsNewContent && path.isEmpty
    }

    /// Liga `from` a `to` com uma seta que chega em `to`; desfazer a tira, refazer a devolve com o mesmo id.
    /// - Returns: a ligação criada; `nil` quando ligar não vale agora ou o domínio recusou (o aviso fica em `lastError`). Quem
    ///   chama já cancela o gesto solto no próprio cartão ou no vazio, para não mostrar aviso de uma ação que a pessoa desistiu.
    @discardableResult
    func connect(from: UUID, to: UUID) -> BoardConnector? {
        guard canConnect, let model, let connector = model.addConnector(from: from, to: to) else { return nil }
        recordCreation("Ligar Cartões", connectors: [connector.id])
        playGlint(of: connector.id)
        captureBoardIfNeeded()
        return connector
    }

    /// Apaga a ligação; desfazer a devolve no mesmo lugar da lista, com a mesma ponta e a mesma cor.
    func deleteConnector(id: UUID) {
        guard !isClosed, let model, model.board.connector(id: id) != nil,
            recordUndo("Apagar Ligação", connectors: [id], { model.removeConnectors(ids: [id]) })
        else { return }
        captureBoardIfNeeded()
    }

    /// Apaga a ligação marcada (⌫ com uma ligação marcada, que vem antes dos cartões marcados).
    /// - Returns: `false` quando não há ligação marcada, e ⌫ segue para os cartões.
    @discardableResult
    func deleteSelectedConnector() -> Bool {
        guard let id = selectedConnectorID, model?.board.connector(id: id) != nil else { return false }
        deleteConnector(id: id)
        return true
    }

    /// Inverte o sentido da ligação: a seta passa a apontar para o cartão de onde ela saía.
    func reverseConnector(id: UUID) {
        changeConnector(named: "Inverter Ligação", id: id) { $0.reverseConnector(id: id) }
    }

    /// Se a ligação pode ser invertida: não quando o sentido contrário entre os mesmos cartões já tem outra ligação (uma por sentido).
    func canReverseConnector(id: UUID) -> Bool {
        guard let board = model?.board, let connector = board.connector(id: id) else { return false }
        return board.isValidConnector(connector.reversed())
    }

    /// Muda onde a ligação tem seta: em nenhuma ponta, só na chegada ou nas duas.
    func setConnectorHead(_ head: BoardConnector.Head, id: UUID) {
        changeConnector(named: "Mudar Ponta da Ligação", id: id) { $0.setConnectorHead(head, id: id) }
    }

    /// Muda a cor da ligação; `nil` volta à cor padrão da tela, que acompanha o claro e o escuro.
    func setConnectorColor(_ color: InkColor?, id: UUID) {
        changeConnector(named: "Mudar Cor da Ligação", id: id) { $0.setConnectorColor(color, id: id) }
    }

    /// Liga a ferramenta Ligar Cartões (menu Desenhar, tecla C, painel). Tira a marcação de cartões e de ligação, como as
    /// ferramentas de desenho: as duas coisas disputariam o mesmo clique.
    func selectConnectTool() {
        guard canConnect else { return }
        clearSelection()
        ink.selectConnect()
    }

    /// Os dois cartões marcados, na ordem em que a ligação vai: sai do primeiro marcado e chega no segundo (`markingOrder`). O que
    /// foi marcado pelo retângulo, sem ordem de clique, vem depois, na ordem do mural. `nil` sem exatamente dois marcados ou quando
    /// ligar não vale agora.
    var markedPairToConnect: (from: UUID, to: UUID)? {
        let marked = currentSelection
        guard canConnect, marked.count == 2, let model else { return nil }
        var ordered = markingOrder.filter { marked.contains($0) }
        for item in model.board.items where marked.contains(item.id) && !ordered.contains(item.id) {
            ordered.append(item.id)
        }
        guard ordered.count == 2 else { return nil }
        return (ordered[0], ordered[1])
    }

    /// Cartão › Ligar Marcados: liga do primeiro cartão marcado ao segundo, com desfazer. A marcação fica, para a pessoa seguir
    /// com os mesmos cartões.
    func connectMarked() {
        guard let pair = markedPairToConnect else { return }
        connect(from: pair.from, to: pair.to)
    }

    /// Faz a mudança no domínio dentro do desfazer, com o nome do menu Editar; nada é registrado quando a ligação já estava assim.
    private func changeConnector(named name: LocalizedStringResource, id: UUID, _ change: (BoardModel) -> Bool) {
        guard !isClosed, let model, model.board.connector(id: id) != nil,
            recordUndo(name, connectors: [id], { change(model) })
        else { return }
        captureBoardIfNeeded()
    }
}
