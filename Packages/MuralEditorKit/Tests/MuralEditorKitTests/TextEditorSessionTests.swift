import AppKit
import MuralKit
import Testing

@testable import MuralEditorKit

@MainActor
@Suite("Sessão do editor de texto")
struct TextEditorSessionTests {
    @Test("Sair do app pergunta só com texto no documento")
    func quitAsksOnlyWithText() {
        let session = TextEditorSession()
        #expect(!session.shouldAskBeforeQuit)
        session.document.text = "  \n"
        #expect(!session.shouldAskBeforeQuit, "só espaços não é texto")
        session.document.text = "Rascunho"
        #expect(session.shouldAskBeforeQuit)
        session.document.clear()
        #expect(!session.shouldAskBeforeQuit)
    }

    @Test("Um app que guarda o texto sozinho nunca pergunta antes de fechar ou sair")
    func quitNeverAsksWhenTheAppKeepsTheText() {
        let session = TextEditorSession()
        session.keepsTextOnClose = true
        session.document.text = "Rascunho"
        #expect(!session.shouldAskBeforeQuit)
        session.keepsTextOnClose = false
        #expect(session.shouldAskBeforeQuit, "o padrão continua perguntando, como o editor do Buvard")
    }

    @Test("Colar no mural só vale com texto e com quem receba o pedido")
    func pasteNeedsTextAndAReceiver() {
        let session = TextEditorSession()
        session.document.text = "Rascunho"
        #expect(!session.canRequestPaste, "sem a galeria ligada o botão fica desligado")
        session.onPasteRequested = {}
        #expect(session.canRequestPaste)
        session.document.clear()
        #expect(!session.canRequestPaste)
    }

    @Test("O painel abre em branco com a janela fechada, mas não apaga o texto de uma janela aberta")
    func openBlankKeepsTextOfAnOpenWindow() {
        let session = TextEditorSession()
        var opened = 0
        session.openWindow = { opened += 1 }
        session.document.text = "Sobrou"
        session.openBlank()
        #expect(session.document.isEmpty, "janela fechada: começa em branco")

        session.document.text = "Da pessoa"
        session.isOpen = true
        session.openBlank()
        #expect(session.document.text == "Da pessoa")
        #expect(opened == 2, "nos dois casos a janela abre (ou volta para a frente)")
    }

    @Test("Sem quem abra a janela, abrir em branco só limpa o documento")
    func openBlankWithoutOpener() {
        let session = TextEditorSession()
        session.document.text = "Sobrou"
        session.openBlank()
        #expect(session.document.isEmpty)
    }

    @Test("Falha na gravação de saída precisa de confirmação mesmo após o fechamento da janela")
    func failedSaveAfterClosingWindowRequiresConfirmation() async throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "Sessão \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        let session = TextEditorSession()
        let autosave = EditorAutosave(root: place.appending(path: EditorAutosave.folderName, directoryHint: .isDirectory))
        session.keepsTextOnClose = true
        session.autosave = autosave
        session.document.text = "Rascunho"
        #expect(await autosave.saveNow(session.document) == .saved)

        session.document.insertCards([.music(MusicSnapshot(kind: .song, title: "Faixa", duration: .nan))])
        #expect(autosave.lastSave == .saved)
        #expect(session.closeQuestion == nil)
        let result = await autosave.saveNow(session.document)
        #expect(result == .notSaved)
        let question = try #require(session.terminationQuestion(after: result, systemQuit: false, hasWindow: false))
        #expect(question.title == "Fechar sem guardar as últimas mudanças?")
        #expect(!question.discardsText)
        #expect(session.document.text.contains("Rascunho"))
        #expect(session.terminationQuestion(after: result, systemQuit: true, hasWindow: true) == question)
        #expect(session.terminationQuestion(after: result, systemQuit: true, hasWindow: false) == nil)

        session.document.clear()
        #expect(session.closeQuestion == nil)

        session.document.text = "Rascunho"
        session.keepsTextOnClose = false
        #expect(session.closeQuestion == .discard)
    }

    @Test("A saída só pede confirmação para mudanças ou anexos que ficaram fora do rascunho")
    func terminationQuestionFollowsSaveResult() {
        let session = TextEditorSession()
        session.keepsTextOnClose = true
        #expect(session.terminationQuestion(after: .notSaved, systemQuit: false, hasWindow: false) == nil)

        session.document.text = "Rascunho"
        #expect(session.terminationQuestion(after: .saved, systemQuit: false, hasWindow: false) == nil)
        #expect(
            session.terminationQuestion(after: .imagesLeftOut(1), systemQuit: false, hasWindow: false)
                == TextEditorWording.closeQuestion(for: .imagesLeftOut(1)))
        #expect(session.terminationQuestion(after: .imagesLeftOut(1), systemQuit: true, hasWindow: true) == nil)
    }
}
