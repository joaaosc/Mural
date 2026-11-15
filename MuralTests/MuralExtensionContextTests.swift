import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Textos autorizados para extensões")
struct MuralExtensionContextTests {
    @Test("Seleção não inclui títulos, anexos ou textos de outros cartões")
    func selectionOnly() {
        let selected = BoardItem(kind: .text, title: "Título", text: "Corpo", caption: "Legenda")
        let other = BoardItem(kind: .text, title: "Privado", text: "Não compartilhar")
        let board = Board(items: [selected, other], freeTexts: [BoardFreeText(text: "Livre")])
        let texts = MuralExtensionContext.texts(in: board, title: nil, selected: [selected.id])
        #expect(texts == ["Título", "Corpo", "Legenda"])
    }

    @Test("Biblioteca inclui campos nativos das listas e textos livres, sem conteúdo vinculado")
    func nativeFields() {
        let checklist = ChecklistDocument(
            title: "Lista", intro: "Introdução",
            sections: [ChecklistSection(title: "Seção", entries: [ChecklistEntry(text: "Tarefa", isDone: true)])])
        let item = BoardItem(kind: .checklist, title: "Lista", checklist: checklist)
        let board = Board(items: [item], freeTexts: [BoardFreeText(text: "Livre")])
        #expect(
            MuralExtensionContext.texts(in: board, title: "Mural") == [
                "Mural", "Lista", "Introdução", "Seção", "Tarefa", "Livre",
            ])
    }
}
