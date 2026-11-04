import Foundation
import MuralKit

/// O que as linhas das ligações precisam e só muda com o conteúdo do mural: as ligações com as pontas nos cartões soltos e os
/// cartões soltos por id. Um arrasto pede as linhas a cada quadro; com este cache, cada quadro só corta retângulos.
///
/// Fica num `@State` do canvas como cache, sem observação: a revisão do modelo (`boardRevision`) e a identidade dele dizem
/// quando refazer, e nenhuma view depende de ler o cache mudando.
final class ConnectorLayoutCache {
    private var modelID: ObjectIdentifier?
    private var revision: UInt64 = 0
    private(set) var resolved: [ConnectorGeometry.Resolved] = []
    private(set) var rootItems: [UUID: BoardItem] = [:]

    /// Refaz o cache se o mural mudou desde a última vez (ou se é outro mural, numa troca de aba).
    func update(for model: BoardModel) {
        let id = ObjectIdentifier(model)
        guard modelID != id || revision != model.boardRevision else { return }
        modelID = id
        revision = model.boardRevision
        let board = model.board
        guard !board.connectors.isEmpty else {
            resolved = []
            rootItems = [:]
            return
        }
        resolved = ConnectorGeometry.resolve(board.connectors, rootIDs: ConnectorGeometry.rootIDs(of: board.items))
        var roots: [UUID: BoardItem] = [:]
        for item in board.items where item.parentID == nil && roots[item.id] == nil { roots[item.id] = item }
        rootItems = roots
    }
}
