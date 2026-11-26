import MuralDiagram
import MuralKit
import Observation
import SwiftUI

/// O diagrama que está na folha de edição. Mora no mural (`BoardCanvasView`), e não no `DiagramCanvasItem`: o item sai da árvore
/// quando outro Mac apaga o diagrama ou quando ele sai da área desenhada, e a folha presa a ele fecharia levando a edição junto.
@MainActor
@Observable
final class DiagramEditing {
    /// O diagrama como estava ao abrir a folha; `nil` com a folha fechada.
    var item: BoardDiagram?

    /// O diagrama em edição deixou de existir no mural (apagado em outro Mac): a folha segue aberta, com aviso.
    func isMissing(in board: Board) -> Bool {
        guard let item else { return false }
        return !board.diagrams.contains { $0.id == item.id }
    }
}

/// A folha de editar diagrama do mural, presa ao mural e não ao diagrama. Mantém a edição quando o diagrama some do mural e
/// oferece inseri-la como um diagrama novo.
struct DiagramEditSheetHost: ViewModifier {
    @Bindable var editing: DiagramEditing
    let model: BoardModel
    /// `nil` com o mural só leitura: a folha avisa e não grava.
    let onUpdate: ((BoardDiagram, DiagramChange) -> Void)?
    /// O mesmo caminho do "Duplicar Diagrama": um diagrama novo, com id novo, a partir do que a folha tem.
    let onInsertCopy: ((BoardDiagram) -> Void)?

    func body(content: Content) -> some View {
        content.sheet(item: $editing.item) { item in
            // Uma view própria lê o mural no corpo dela: assim o aviso aparece quando o diagrama some com a folha aberta.
            DiagramEditSheetContent(editing: editing, model: model, item: item, onUpdate: onUpdate, onInsertCopy: onInsertCopy)
        }
    }
}

struct DiagramEditSheetContent: View {
    let editing: DiagramEditing
    let model: BoardModel
    let item: BoardDiagram
    let onUpdate: ((BoardDiagram, DiagramChange) -> Void)?
    let onInsertCopy: ((BoardDiagram) -> Void)?

    /// O diagrama que a folha recebe: o do mural agora, e não a foto de quando ela abriu. Senão Salvar desfaria a posição que
    /// outro Mac deu ao diagrama com a folha aberta (o conteúdo que a folha edita continua sendo o dela). Apagado, vale o da abertura.
    var sheetItem: BoardDiagram { model.board.diagrams.first { $0.id == item.id } ?? item }

    var body: some View {
        DiagramEditorSheet(
            item: sheetItem, isMissing: editing.isMissing(in: model.board), onSave: save, onInsertAsNew: insertAction
        )
        .task {
            // Só com `-uiTesting` e o argumento próprio: simula o outro Mac apagando o diagrama com a folha aberta.
            guard LaunchConfiguration.removesEditedDiagram else { return }
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            model.deleteDiagram(id: item.id)
        }
    }

    private var insertAction: ((BoardDiagram) -> Bool)? {
        guard onInsertCopy != nil else { return nil }
        return { insertAsNew($0) }
    }

    // shortcut: `onUpdate` não devolve se o mural gravou; só o diagrama apagado é tratado (a folha fica aberta, ver `isMissing`).
    // Trocar o tipo para devolver `Bool` quando `RootView` e a sessão puderem mudar.
    func save(_ saved: BoardDiagram) -> Bool {
        guard let onUpdate else { return false }
        onUpdate(saved, .edit)
        return true
    }

    /// Vale quando o mural ganhou o diagrama (o teto de diagramas ou o mural só leitura recusam sem erro).
    func insertAsNew(_ edited: BoardDiagram) -> Bool {
        guard let onInsertCopy else { return false }
        let before = model.board.diagrams.count
        onInsertCopy(edited)
        return model.board.diagrams.count > before
    }
}
