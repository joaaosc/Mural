import Foundation
import MuralKit

/// Onde o mural é gravado. Os testes e os perfis manuais usam pastas próprias.
enum LaunchConfiguration {
    #if DEBUG || MURAL_PROFILING
    private static let hostedLibrary = FileManager.default.temporaryDirectory.appending(
        path: "Hosted-\(UUID().uuidString)", directoryHint: .isDirectory)
    #endif

    static var isTestHost: Bool {
        #if DEBUG || MURAL_PROFILING
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }

    static var isManualTesting: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-manualTesting")
        #else
        usesPerformanceFixture()
        #endif
    }

    static var isUITesting: Bool {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep")
        #else
        false
        #endif
    }

    /// No uso normal (e sempre em Release), excluir um mural o envia à Lixeira do macOS; só nos testes de interface remove direto.
    static func usesTrashOnDelete(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        #if DEBUG
        !(arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep"))
        #else
        true
        #endif
    }

    /// Preferências de teste: os testes de interface e a fixture de desempenho leem e gravam a suíte dos testes, nunca as
    /// preferências reais da pessoa (o teste do tema grava a receita de cor).
    static func usesIsolatedPreferences(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        #if DEBUG
        arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep") || usesPerformanceFixture(arguments: arguments)
        #else
        usesPerformanceFixture(arguments: arguments)
        #endif
    }

    /// `-uiTestingImportedBoard` (junto de `-uiTesting`): todo mural da janela vale como importado de arquivo, para conferir o que
    /// um mural que não é "próprio" não faz (rodar atalho).
    static var treatsBoardsAsImported: Bool {
        #if DEBUG
        isUITesting && ProcessInfo.processInfo.arguments.contains("-uiTestingImportedBoard")
        #else
        false
        #endif
    }

    #if DEBUG
    /// `-uiTestingShortcutsDenied` (junto de `-uiTesting`): o Atalhos falso nega a permissão de Automação, para conferir a folha
    /// sem acesso.
    static var deniesShortcuts: Bool {
        isUITesting && ProcessInfo.processInfo.arguments.contains("-uiTestingShortcutsDenied")
    }
    #endif

    static var shouldCheckPurchaseAtLaunch: Bool {
        #if DEBUG
        !WelcomePolicy.isRunningTests
        #else
        true
        #endif
    }

    /// `-uiTestingPurchaseUnverified` (junto de `-uiTesting`): a verificação de compra começa "não validada", para conferir a seção
    /// "App Store" dos Ajustes, que sem problema não aparece.
    static var showsUnverifiedPurchase: Bool {
        #if DEBUG
        isUITesting && ProcessInfo.processInfo.arguments.contains("-uiTestingPurchaseUnverified")
        #else
        false
        #endif
    }

    /// Execuções de teste (de interface, manuais ou de desempenho) não restauram a janela do lançamento anterior: o tamanho
    /// guardado por capturas ou conferências manuais faria cada rodada começar com um quadro diferente. O teste das abas
    /// reabertas (`-uiTestingRestoresWindows`) liga a restauração só para ele: é ela que traz as abas de volta.
    static func restoresWindows(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        #if DEBUG
        guard !arguments.contains("-manualTesting") else { return false }
        let isUITesting = arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep")
        return !isUITesting || arguments.contains("-uiTestingRestoresWindows")
        #else
        !usesPerformanceFixture(arguments: arguments)
        #endif
    }

    /// Perfil manual determinístico do canvas; só vale junto de `-manualTesting`.
    static func usesPerformanceFixture(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        #if DEBUG || MURAL_PROFILING
        #if DEBUG
        if arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep") { return false }
        #endif
        return arguments.contains("-manualTesting") && arguments.contains("-performanceFixture")
        #else
        false
        #endif
    }

    /// `-uiTesting`: começa do mural de exemplo, apagando a pasta dos testes de interface (só ela).
    /// `-uiTestingKeep`: reabre a pasta de testes sem apagar (teste de persistência).
    static func store(arguments explicitArguments: [String]? = nil) -> BoardStore {
        let root = libraryRoot(arguments: explicitArguments)
        #if DEBUG
        let arguments = explicitArguments ?? ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTesting") {
            do {
                try resetTestLibrary(root, expectedName: "MuralUITests")
            } catch {
                preconditionFailure("Não foi possível preparar a biblioteca de testes.")
            }
            seedBoards(count: seededBoardCount(arguments: arguments), in: root, arguments: arguments)
            seedUnreadableOrganization(in: root, arguments: arguments)
            seedUnreadableBoard(in: root, arguments: arguments)
        }
        #endif
        return BoardStore(directory: root)
    }

    #if DEBUG
    /// `-uiTestingUnreadableOrganization` (junto de `-uiTesting`): deixa na biblioteca dos testes de interface um
    /// `Organization.json` de uma versão futura, para o app abrir com favoritos e pastas em somente leitura e o teste conferir o
    /// aviso e o "Recomeçar…". Só mexe na pasta dos testes (`root` já é a dela quando o `-uiTesting` está na linha).
    private static func seedUnreadableOrganization(in root: URL, arguments: [String]) {
        guard arguments.contains("-uiTesting"), arguments.contains("-uiTestingUnreadableOrganization") else { return }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? Data(#"{"schemaVersion": 9999}"#.utf8).write(to: root.appendingPathComponent(LibraryOrganizationStore.fileName))
    }

    /// `-uiTestingUnreadableBoard` (junto de `-uiTesting`): deixa na pasta dos testes de interface um pacote de mural com o
    /// manifesto estragado, para o teste conferir o aviso de murais ilegíveis. Só mexe na pasta dos testes.
    static func seedUnreadableBoard(in root: URL, arguments: [String]) {
        guard arguments.contains("-uiTesting"), arguments.contains("-uiTestingUnreadableBoard") else { return }
        let package = root.appendingPathComponent("Boards/00000000-0000-0000-0000-0000000000AA.mural", isDirectory: true)
        try? FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try? Data("{".utf8).write(to: package.appendingPathComponent("manifest.json"))
    }

    /// `-uiTestingBoards N` (junto de `-uiTesting`): cria N murais vazios, "Mural 01"…, na biblioteca dos testes de interface,
    /// para as conferências da galeria com muitos murais. O par vem antes de `-uiTesting` na linha de comando.
    static func seededBoardCount(arguments: [String] = ProcessInfo.processInfo.arguments) -> Int {
        guard let index = arguments.firstIndex(of: "-uiTestingBoards"), index + 1 < arguments.count,
            let count = Int(arguments[index + 1]), count > 0
        else { return 0 }
        return min(count, 200)
    }
    #endif

    /// `-uiTestingWindowWidth N` (junto de `-uiTesting`): abre a janela com N pt de largura, para conferir a barra em
    /// janelas estreitas sem arrastar a borda (o arrasto no XCUITest é instável). Fora dos testes não vale.
    static func testWindowWidth(arguments: [String] = ProcessInfo.processInfo.arguments) -> CGFloat? {
        #if DEBUG
        guard ["-uiTesting", "-uiTestingKeep", "-manualTesting"].contains(where: arguments.contains) else { return nil }
        guard let index = arguments.firstIndex(of: "-uiTestingWindowWidth"), index + 1 < arguments.count,
            let width = Double(arguments[index + 1]), width >= 600
        else {
            // Nos testes de interface a largura nunca vem de um quadro guardado nem de um gerenciador de janelas (mesma de `MuralApp`).
            return arguments.contains("-manualTesting") ? nil : 1_240
        }
        return min(width, 4_000)
        #else
        nil
        #endif
    }

    /// O conteúdo do rascunho da primeira abertura: o exemplo localizado para quem usa o app (e para o roteiro localizado quando
    /// `-uiTestingLocalizedSample` acompanha `-uiTesting`), o catálogo de cartões (`-uiTestingCardTour`), a fixture de desempenho
    /// (`-manualTesting -performanceFixture`) ou, nos demais testes de interface, a amostra antiga ("The Cottage" e "Alpha").
    static func welcomeSample(
        uiTesting: Bool = isUITesting,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> @Sendable () -> Board {
        #if DEBUG
        if uiTesting {
            if arguments.contains("-uiTestingCardTour") { return { SampleBoard.cardTour() } }
            if !arguments.contains("-uiTestingLocalizedSample") { return { SampleBoard.make() } }
        }
        #endif
        #if DEBUG || MURAL_PROFILING
        if usesPerformanceFixture(arguments: arguments) {
            let strokes = performanceStrokes(arguments: arguments)
            return { PerformanceBoardFixture.make(size: .items2000, mediaDensity: .percent50, strokes: strokes) }
        }
        #endif
        return { SampleBoard.makeLocalized() }
    }

    #if DEBUG
    /// Cria os murais de teste antes de a janela abrir. Bloqueia a partida por um instante (são pacotes vazios), só nos testes.
    private static func seedBoards(count: Int, in root: URL, arguments: [String]) {
        guard count > 0 else { return }
        let initialBoard = welcomeSample(uiTesting: true, arguments: arguments)
        let prefix =
            arguments.contains("-uiTestingLocalizedSample")
            ? String(localized: "Mural", comment: "Substantivo de um quadro no app; usado nos murais de teste da galeria")
            : "Mural"
        let finished = DispatchSemaphore(value: 0)
        Task.detached {
            let library = BoardLibrary(rootDirectory: root, initialBoard: initialBoard)
            for number in 1...count {
                do {
                    _ = try await library.createNamedBoard(String(format: "%@ %02d", prefix, number))
                } catch {
                    FileHandle.standardError.write(Data("uiTestingBoards: \(error)\n".utf8))
                }
            }
            finished.signal()
        }
        finished.wait()
    }
    #endif

    /// Raiz da biblioteca: a pasta padrão do app, a pasta dos testes de interface, a da conferência
    /// manual (`-manualTesting`) ou a pasta dedicada do perfil estrutural. Só calcula o endereço,
    /// sem criar nem apagar nada.
    ///
    /// A conferência manual tem pasta própria porque cada teste de interface apaga a sua ao abrir o app,
    /// mesmo com outra cópia do Buvard aberta nela: as imagens dos murais dessa cópia sumiriam do disco.
    static func libraryRoot(arguments explicitArguments: [String]? = nil) -> URL {
        let base = BoardStore.defaultDirectory()
        #if DEBUG || MURAL_PROFILING
        if explicitArguments == nil, isTestHost { return hostedLibrary }
        let arguments = explicitArguments ?? ProcessInfo.processInfo.arguments
        let parent = base.deletingLastPathComponent()
        #if DEBUG
        if arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep") {
            return parent.appendingPathComponent("MuralUITests", isDirectory: true)
        }
        #endif
        if usesPerformanceFixture(arguments: arguments) {
            return parent.appendingPathComponent("MuralPerformanceTests", isDirectory: true)
        }
        #if DEBUG
        if arguments.contains("-manualTesting") {
            return parent.appendingPathComponent("MuralManualTests", isDirectory: true)
        }
        #endif
        #endif
        return base
    }

    #if DEBUG || MURAL_PROFILING
    // Uma seleção de raiz incorreta nunca pode transformar a limpeza em exclusão da biblioteca real.
    static func resetTestLibrary(_ root: URL, expectedName: String, base: URL = BoardStore.defaultDirectory()) throws {
        let expected = base.deletingLastPathComponent().appendingPathComponent(expectedName, isDirectory: true)
        guard ["MuralUITests", "MuralPerformanceTests"].contains(expectedName),
            root.standardizedFileURL == expected.standardizedFileURL,
            root.resolvingSymlinksInPath() != base.resolvingSymlinksInPath()
        else { throw CocoaError(.fileWriteNoPermission) }
        if FileManager.default.fileExists(atPath: root.path) {
            guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                throw CocoaError(.fileWriteNoPermission)
            }
            try FileManager.default.removeItem(at: root)
        }
    }

    /// Recria somente a pasta dedicada do perfil, sem tocar na biblioteca real ou na pasta dos testes de UI.
    /// O argumento exige `-manualTesting` para não virar uma operação destrutiva acidental em uma execução comum.
    /// O conteúdo da fixture entra pelo `welcomeSample` do bootstrap, evitando o caminho de backup legado (os cartões
    /// sintéticos de mídia da fixture não levam arquivos reais em `Items/`).
    static func preparePerformanceFixtureIfRequested(
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) {
        guard usesPerformanceFixture(arguments: arguments) else { return }
        let root = libraryRoot(arguments: arguments)
        do {
            try resetTestLibrary(root, expectedName: "MuralPerformanceTests")
        } catch {
            preconditionFailure("Não foi possível preparar a fixture de performance: \(error)")
        }
    }

    /// Quantos traços de tinta sintéticos a fixture de desempenho leva: `-performanceStrokes <n>`, de 0 até o teto do mural
    /// (`Board.maximumInkStrokes`). Sem o argumento, ou com um valor que não é número, nenhum: a fixture fica a de antes.
    static func performanceStrokes(arguments: [String] = ProcessInfo.processInfo.arguments) -> Int {
        guard let index = arguments.firstIndex(of: "-performanceStrokes"), arguments.indices.contains(index + 1),
            let count = Int(arguments[index + 1])
        else { return 0 }
        return min(max(count, 0), Board.maximumInkStrokes)
    }
    #endif

    /// Pasta das imagens e dos ícones de prévia dos links de um mural: `<raiz>/LinkPreviews/<uuid do mural>`.
    static func linkPreviewsDirectory(
        for boardID: BoardID, arguments: [String]? = nil
    ) -> URL {
        linkPreviewsDirectoryProvider(arguments: arguments)(boardID)
    }

    /// O mesmo endereço como função que não depende do ator principal, para a biblioteca chamar de onde roda (a raiz é fixada agora).
    static func linkPreviewsDirectoryProvider(
        arguments: [String]? = nil
    ) -> @Sendable (BoardID) -> URL {
        let root = libraryRoot(arguments: arguments).appendingPathComponent("LinkPreviews", isDirectory: true)
        return { root.appendingPathComponent($0.rawValue.uuidString, isDirectory: true) }
    }

    /// Quem busca as prévias dos links: nos testes de interface, um buscador falso, sem rede; no resto, o de verdade.
    static func linkPreviewFetcher(arguments: [String] = ProcessInfo.processInfo.arguments) -> any LinkPreviewFetching {
        #if DEBUG
        if arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep") { return FixtureLinkPreviewFetcher() }
        #endif
        return SystemLinkPreviewFetcher()
    }

    /// Quem baixa as capas de música: nos testes de interface, um buscador falso, sem rede; no resto, o de verdade.
    static func musicArtworkFetcher(arguments: [String] = ProcessInfo.processInfo.arguments) -> any MusicArtworkFetching {
        #if DEBUG
        if arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep") { return FixtureMusicArtworkFetcher() }
        #endif
        return SystemMusicArtworkFetcher()
    }

    /// Quem busca livros: nos testes de interface, a busca falsa sem rede; em desenvolvimento com `-bookSearchAppleStore`,
    /// a loja da Apple (Rota A, preservada); no restante, o catálogo aberto Open Library (Rota B, metadados CC0).
    static func bookSearch(arguments: [String] = ProcessInfo.processInfo.arguments) -> any BookSearchProviding {
        #if DEBUG
        if arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep") { return FakeBookSearch() }
        if arguments.contains("-bookSearchAppleStore") { return ITunesBookSearch() }
        #endif
        return OpenLibraryBookSearch()
    }

    #if DEBUG
    static func cloudSync(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        hasCloudKitEntitlement: Bool = CloudAvailability.hasCloudKitEntitlement
    ) -> CloudSyncMode {
        if arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep") { return .inMemory }
        guard !arguments.contains("-manualTesting") else { return .off }
        guard environment["XCTestConfigurationFilePath"] == nil else { return .off }
        return hasCloudKitEntitlement ? .cloudKit : .off
    }

    static func mirrorsToICloudDrive(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        hasCloudDocumentsEntitlement: Bool = CloudAvailability.hasCloudDocumentsEntitlement
    ) -> Bool {
        let testArguments = ["-uiTesting", "-uiTestingKeep", "-manualTesting", "-performanceFixture"]
        guard !arguments.contains(where: testArguments.contains) else { return false }
        guard environment["XCTestConfigurationFilePath"] == nil else { return false }
        return hasCloudDocumentsEntitlement
    }
    #endif

    /// Se o detalhe de um link carrega a página de verdade: nos testes de interface, não; ele mostra uma página
    /// local de exemplo (`FixtureLinkPage`), sem rede.
    static func loadsLivePages(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        #if DEBUG
        !(arguments.contains("-uiTesting") || arguments.contains("-uiTestingKeep"))
        #else
        true
        #endif
    }
}
