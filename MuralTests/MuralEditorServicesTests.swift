import AppKit
import MuralEditorKit
import MuralKit
import Testing

@testable import Mural

/// O editor de texto do pacote dentro do Mural: os serviços que o app lhe dá, as medidas que os dois precisam combinar, a escolha
/// entre o app separado e a janela do Mural e a saída do app com texto no editor.
@MainActor
@Suite("Editor de texto no Mural")
struct MuralEditorServicesTests {
    @Test("O anexo do editor tem a medida da tira do cartão embutido do Mural")
    func attachmentMatchesTheStrip() {
        let services = MuralEditorServices(music: FakeMusic(arguments: []))
        #expect(EmbeddedCardStrip.maximumWidth == EditorCardSize.maximumWidth && EmbeddedCardStrip.height == EditorCardSize.height)
        #expect(services.cardCornerRadius == Theme.cardCorner)
        let card = EmbeddedCard.music(MusicSnapshot(kind: .album, title: "Abbey Road"))
        #expect(services.cardLabel(for: card, title: "Abbey Road") == EmbeddedCardWording.label(for: card, title: "Abbey Road"))
    }

    @Test("Os itens de Inserir usam os símbolos dos botões de criar do Mural")
    func insertionSymbolsMatchCreation() {
        for insertion in TextEditorInsertion.allCases {
            guard let kind = insertion.itemKind else { continue }
            #expect(insertion.symbolName == kind.creationSymbol, "\(insertion)")
        }
    }

    @Test("No Mural, o Inserir tem todos os itens: há busca de música e lembretes")
    func muralOffersEveryInsertion() {
        let services = MuralEditorServices(music: FakeMusic(arguments: []))
        #expect(TextEditorInsertion.available(in: services) == TextEditorInsertion.allCases)
    }

    @Test("A busca de música do editor usa o catálogo do tocador e devolve a falha")
    func musicSearchGoesThroughThePlayer() async throws {
        let fake = FakeMusic(arguments: [])
        let catalog = MuralMusicCatalog(provider: fake)
        #expect(try await catalog.search(term: "disco").map(\.title) == ["Disco Inventado"])
        #expect(try await catalog.search(term: "nada").isEmpty)
        fake.searchError = .failed
        await #expect(throws: MusicPlaybackError.failed) { try await catalog.search(term: "disco") }
    }

    @Test("O editor abre como app separado por padrão; desligado nos Ajustes ou por argumento, abre a janela do Mural")
    func separateAppPreference() throws {
        let suite = "EditorHelperLauncherTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(EditorHelperLauncher.usesSeparateApp(defaults), "sem valor guardado, vale o app separado")
        defaults.set(false, forKey: EditorHelperLauncher.separateAppKey)
        #expect(!EditorHelperLauncher.usesSeparateApp(defaults))
        // O "-editorAsSeparateApp NO" dos argumentos de lançamento chega como texto.
        defaults.set("NO", forKey: EditorHelperLauncher.separateAppKey)
        #expect(!EditorHelperLauncher.usesSeparateApp(defaults))
        defaults.set(true, forKey: EditorHelperLauncher.separateAppKey)
        #expect(EditorHelperLauncher.usesSeparateApp(defaults))
        // O interruptor dos Ajustes grava pelo lançador e é lido pelo mesmo leitor.
        EditorHelperLauncher.setUsesSeparateApp(false, defaults: defaults)
        #expect(!EditorHelperLauncher.usesSeparateApp(defaults))
        let helper = EditorHelperLauncher.helperURL
        #expect(helper.lastPathComponent == "Editor do Mural.app" && helper.deletingLastPathComponent().lastPathComponent == "Helpers")
    }

    @Test("Com o editor como app separado, o texto fica com o auxiliar e sair do Mural não pergunta nada")
    func quitDoesNotAskForTheHelperText() {
        let delegate = MuralAppDelegate()
        delegate.textEditor = TextEditorSession()
        delegate.openSessions = OpenBoardSessions()
        delegate.confirmQuitWithEditorText = {
            Issue.record("o texto do auxiliar não é do Mural")
            return true
        }
        #expect(delegate.applicationShouldTerminate(.shared) == .terminateNow)
    }

    @Test("Sem ação registrada, abrir o editor devolve falso")
    func openerWithoutAction() {
        #expect(TextEditorOpener().open() == false)
    }

    @Test("O delegado do app pergunta antes de sair com texto no editor e deixa sair se a pessoa descarta")
    func delegateAsksBeforeQuitting() {
        let delegate = MuralAppDelegate()
        let session = TextEditorSession()
        session.document.text = "Rascunho"
        delegate.textEditor = session
        var asked = 0
        delegate.confirmQuitWithEditorText = {
            asked += 1
            return false
        }
        #expect(delegate.applicationShouldTerminate(.shared) == .terminateCancel)
        #expect(asked == 1)

        delegate.confirmQuitWithEditorText = { true }
        delegate.openSessions = OpenBoardSessions()
        #expect(delegate.applicationShouldTerminate(.shared) == .terminateNow)

        session.document.clear()
        delegate.confirmQuitWithEditorText = {
            Issue.record("não deveria perguntar sem texto")
            return true
        }
        #expect(delegate.applicationShouldTerminate(.shared) == .terminateNow)
    }
}
