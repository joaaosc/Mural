import AppKit
import MuralEditorKit
import MuralKit
import Testing

@testable import Mural

/// O editor de texto do pacote dentro do Buvard: os serviços que o app lhe dá, as medidas que os dois precisam combinar, a escolha
/// entre o app separado e a janela do Buvard e a saída do app com texto no editor.
@MainActor
@Suite("Editor de texto no Mural")
struct MuralEditorServicesTests {
    @Test("O anexo do editor tem a medida da tira do cartão embutido do Buvard")
    func attachmentMatchesTheStrip() {
        let services = MuralEditorServices(music: FakeMusic(arguments: []))
        #expect(EmbeddedCardStrip.maximumWidth == EditorCardSize.maximumWidth && EmbeddedCardStrip.height == EditorCardSize.height)
        #expect(services.cardCornerRadius == Theme.cardCorner)
        let card = EmbeddedCard.music(MusicSnapshot(kind: .album, title: "Abbey Road"))
        #expect(services.cardLabel(for: card, title: "Abbey Road") == EmbeddedCardWording.label(for: card, title: "Abbey Road"))
    }

    @Test("Os itens de Inserir usam os símbolos dos botões de criar do Buvard")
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
        fake.searchError = .regionUnavailable
        await #expect(throws: EditorMusicSearchError.regionUnavailable) { try await catalog.search(term: "disco") }
    }

    @Test("O editor abre como app separado por padrão; desligado nos Ajustes ou por argumento, abre a janela do Buvard")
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
        #expect(helper.lastPathComponent == "Editor do Buvard.app" && helper.deletingLastPathComponent().lastPathComponent == "Helpers")
    }

    @Test("Sem ação registrada, abrir o editor devolve falso")
    func openerWithoutAction() {
        #expect(TextEditorOpener().open() == false)
    }

    /// O texto do Editor do Buvard fica em outro processo: a saída do Buvard só olha o editor de dentro dele, qualquer que seja a
    /// preferência. Sem texto nele, sai sem perguntar.
    @Test("O delegado do app pergunta antes de sair com texto no editor e deixa sair se a pessoa descarta")
    func delegateAsksBeforeQuitting() {
        let delegate = MuralAppDelegate()
        delegate.requestTermination = { Issue.record("não deveria pedir a saída de novo") }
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
