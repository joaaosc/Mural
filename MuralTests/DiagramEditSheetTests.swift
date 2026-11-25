import MuralDiagram
import MuralKit
import Testing

@testable import Mural

/// A folha de editar diagrama quando o diagrama some do mural: o que ela deixa fazer.
@Suite("Folha de editar diagrama")
@MainActor
struct DiagramEditSheetTests {
    @Test("Salvar fica desabilitado com o diagrama apagado em outro Mac, e vale quando ele está no mural")
    func saveIsDisabledWhenMissing() {
        let model = DiagramEditorModel(diagram: Diagram(nodes: [.init(id: "A", label: "A")]))
        #expect(model.isValid && model.hasNodes)
        #expect(DiagramEditorSheet.canSave(isValid: model.isValid, hasNodes: model.hasNodes, isMissing: false))
        #expect(!DiagramEditorSheet.canSave(isValid: model.isValid, hasNodes: model.hasNodes, isMissing: true))
        #expect(!DiagramEditorSheet.canSave(isValid: model.isValid, hasNodes: false, isMissing: false), "sem nós não salva")
        #expect(!DiagramEditorSheet.canSave(isValid: false, hasNodes: true, isMissing: false), "inválido não salva")
    }

    @Test("Inserir como novo vale com o diagrama apagado, desde que tenha nós e seja válido")
    func insertAsNewNeedsAValidDiagram() {
        #expect(DiagramEditorSheet.canInsertAsNew(isValid: true, hasNodes: true))
        #expect(!DiagramEditorSheet.canInsertAsNew(isValid: true, hasNodes: false))
        #expect(!DiagramEditorSheet.canInsertAsNew(isValid: false, hasNodes: true))
    }

    @Test("O aviso do diagrama apagado só promete inserir como novo quando o botão existe")
    func missingMessagePromisesOnlyWhatExists() {
        #expect(DiagramEditorSheet.missingMessage(canInsertAsNew: true).contains("diagrama novo"))
        let without = DiagramEditorSheet.missingMessage(canInsertAsNew: false)
        #expect(!without.contains("novo") && !without.contains("inseri"))
        #expect(without.contains("apagado em outro Mac"))
    }
}
