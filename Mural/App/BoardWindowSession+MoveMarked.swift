import Foundation
import MuralKit

/// Cartão › Mover Marcados para a Pasta: o caminho sem arrasto do que o arrasto de um grupo sobre uma pasta faz (VoiceOver,
/// Controle por Voz e teclado não arrastam). Usa o mesmo `moveGroupIntoFolder`, com o mesmo desfazer.
extension BoardWindowSession {
    /// As pastas que aceitam TODOS os cartões marcados agora, ordenadas pelo caminho. Vazio sem marcados, sem pastas ou fora do
    /// mural solto (o grupo só se move do mural, como no arrasto).
    var markedFolderDestinations: [FolderDestination] {
        guard acceptsNewContent, path.isEmpty, let model else { return [] }
        let marked = currentSelection
        guard let first = marked.first else { return [] }
        // Uma pasta marcada não é destino de si mesma nem dos outros marcados: ela também sai do lugar.
        let candidates = model.folderDestinations(for: first).filter { !marked.contains($0.id) }
        var accepted = Set(candidates.map(\.id))
        for id in marked.dropFirst() where !accepted.isEmpty {
            accepted.formIntersection(model.folderDestinations(for: id).map(\.id))
        }
        return candidates.filter { accepted.contains($0.id) }
    }

    /// Guarda os cartões marcados na pasta `folderID`, tudo ou nada, com um desfazer só.
    /// - Returns: quantos cartões foram para a pasta; 0 quando a pasta não aceita o grupo agora.
    @discardableResult
    func moveMarkedIntoFolder(_ folderID: UUID) -> Int {
        guard let model, markedFolderDestinations.contains(where: { $0.id == folderID }) else { return 0 }
        let origins = currentSelection.reduce(into: [UUID: BoardPoint]()) { result, id in
            if let position = model.item(id: id)?.position { result[id] = position }
        }
        moveGroupIntoFolder(from: origins, folderID: folderID)
        return origins.keys.filter { model.item(id: $0)?.parentID == folderID }.count
    }
}
