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

    @Test("A pergunta ao fechar segue o rascunho guardado: nenhuma com tudo guardado, a do que ficou de fora, e descartar sem rascunho")
    func closeQuestionFollowsTheSavedDraft() async throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "Sessão \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        let session = TextEditorSession()
        let autosave = EditorAutosave(root: place.appending(path: EditorAutosave.folderName, directoryHint: .isDirectory))
        session.keepsTextOnClose = true
        session.autosave = autosave
        session.document.text = "Rascunho"
        #expect(session.closeQuestion == nil)

        session.document.insertCards([.music(MusicSnapshot(kind: .song, title: "Faixa", duration: .nan))])
        await autosave.saveNow(session.document)
        let question = try #require(session.closeQuestion)
        #expect(question.title == "Fechar sem guardar as últimas mudanças?")
        #expect(!question.discardsText)

        session.document.clear()
        #expect(session.closeQuestion == nil)

        session.document.text = "Rascunho"
        session.keepsTextOnClose = false
        #expect(session.closeQuestion == .discard)
    }

    @Test("Se o armazenamento do rascunho estiver indisponível, fechar com texto pede confirmação")
    func unavailableAutosaveAsksBeforeClosing() {
        let session = TextEditorSession()
        session.keepsTextOnClose = true
        #expect(session.closeQuestion == nil)

        session.document.text = "Rascunho"
        #expect(session.closeQuestion == TextEditorWording.closeQuestion(for: .notSaved))
    }
}
