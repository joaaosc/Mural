import Foundation
import MuralKit
import Testing

@testable import Mural

/// Só caminhos: nenhum destes testes cria ou apaga pastas (`-uiTesting` apagaria a pasta de testes).
@MainActor
struct LaunchConfigurationTests {
    @Test("O app instalado abre uma biblioteca local sem sincronização, espelho ou convites")
    func localLibraryWithoutCloudServices() {
        #if DEBUG
        #expect(LaunchConfiguration.cloudSync(arguments: [], environment: [:]) == .off)
        #expect(!LaunchConfiguration.mirrorsToICloudDrive(arguments: [], environment: [:]))
        #else
        let delegate = MuralAppDelegate()
        #expect(!delegate.responds(to: NSSelectorFromString("application:userDidAcceptCloudKitShareWithMetadata:")))
        #expect(!delegate.responds(to: NSSelectorFromString("application:didReceiveRemoteNotification:")))
        #endif
        #expect(Bundle.main.object(forInfoDictionaryKey: "CKSharingSupported") == nil)
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSUbiquitousContainers") == nil)
    }

    @Test("A raiz da biblioteca é a pasta padrão e, nos testes de interface, uma pasta própria ao lado dela")
    func libraryRootFollowsLaunchArguments() {
        let real = LaunchConfiguration.libraryRoot(arguments: [])

        #expect(real.path == BoardStore.defaultDirectory().path)
        for argument in ["-uiTesting", "-uiTestingKeep"] {
            let testing = LaunchConfiguration.libraryRoot(arguments: ["-quiet", argument])
            #expect(testing.lastPathComponent == "MuralUITests")
            #expect(testing.deletingLastPathComponent().path == real.deletingLastPathComponent().path)
        }
    }

    @Test("O rascunho da primeira abertura é o exemplo localizado no app e a amostra antiga nos testes de interface")
    func welcomeSampleFollowsTheTestMode() {
        let real = LaunchConfiguration.welcomeSample(uiTesting: false, arguments: [])().items.map(\.title)
        let testing = LaunchConfiguration.welcomeSample(uiTesting: true, arguments: ["-uiTesting"])().items.map(\.title)
        let localizedTesting = LaunchConfiguration.welcomeSample(
            uiTesting: true, arguments: ["-uiTesting", "-uiTestingLocalizedSample"]
        )().items.map(\.title)

        #expect(!real.contains("The Cottage"))
        #expect(!real.contains { $0.contains("Lorem") })
        #expect(testing.contains("The Cottage"))
        #expect(testing.contains("Alpha"))
        #expect(localizedTesting == real)
    }

    @Test("-uiTestingBoards lê a quantidade de murais de teste, com teto e sem valores inválidos")
    func seededBoardCountParsesTheValue() {
        #expect(LaunchConfiguration.seededBoardCount(arguments: []) == 0)
        #expect(LaunchConfiguration.seededBoardCount(arguments: ["-uiTestingBoards", "40", "-uiTesting"]) == 40)
        #expect(LaunchConfiguration.seededBoardCount(arguments: ["-uiTestingBoards", "9999"]) == 200)
        #expect(LaunchConfiguration.seededBoardCount(arguments: ["-uiTestingBoards", "abc"]) == 0)
        #expect(LaunchConfiguration.seededBoardCount(arguments: ["-uiTestingBoards"]) == 0)
    }

    @Test("O mural continua sendo gravado na raiz da biblioteca")
    func storeUsesTheLibraryRoot() {
        #expect(LaunchConfiguration.store(arguments: []).directory.path == LaunchConfiguration.libraryRoot(arguments: []).path)
        #expect(
            LaunchConfiguration.store(arguments: ["-uiTestingKeep"]).directory.path
                == LaunchConfiguration.libraryRoot(arguments: ["-uiTestingKeep"]).path)
    }

    @Test("As prévias de link de cada mural ficam em LinkPreviews/<uuid do mural>, dentro da raiz")
    func linkPreviewsDirectoryIsPerBoardInsideTheRoot() {
        let first = BoardID()
        let second = BoardID()

        for arguments in [[], ["-uiTestingKeep"]] {
            let root = LaunchConfiguration.libraryRoot(arguments: arguments)
            let directory = LaunchConfiguration.linkPreviewsDirectory(for: first, arguments: arguments)

            #expect(directory.path == root.path + "/LinkPreviews/" + first.rawValue.uuidString)
            #expect(directory.path != LaunchConfiguration.linkPreviewsDirectory(for: second, arguments: arguments).path)
        }
    }

    @Test("Os testes de interface usam o buscador de prévias falso, sem rede; o resto usa o do sistema")
    func linkPreviewFetcherFollowsLaunchArguments() {
        #expect(LaunchConfiguration.linkPreviewFetcher(arguments: []) is SystemLinkPreviewFetcher)
        #expect(LaunchConfiguration.linkPreviewFetcher(arguments: ["-quiet"]) is SystemLinkPreviewFetcher)
        for argument in ["-uiTesting", "-uiTestingKeep"] {
            #expect(LaunchConfiguration.linkPreviewFetcher(arguments: ["-quiet", argument]) is FixtureLinkPreviewFetcher)
        }
    }

    @Test("A conferência manual usa pasta própria, que os testes de interface não apagam, com prévias e páginas de verdade")
    func manualTestingUsesOwnLibraryWithRealPreviews() {
        let arguments = ["-manualTesting"]
        let manual = LaunchConfiguration.libraryRoot(arguments: arguments)
        let wipedByUITests = LaunchConfiguration.libraryRoot(arguments: ["-uiTesting"])

        #expect(manual.lastPathComponent == "MuralManualTests")
        #expect(manual.deletingLastPathComponent().path == BoardStore.defaultDirectory().deletingLastPathComponent().path)
        #expect(manual.path != wipedByUITests.path)
        #expect(manual.path != BoardStore.defaultDirectory().path)
        #expect(LaunchConfiguration.linkPreviewFetcher(arguments: arguments) is SystemLinkPreviewFetcher)
        #expect(LaunchConfiguration.loadsLivePages(arguments: arguments))
    }

    @Test("A fixture de performance usa uma raiz dedicada e exige o modo manual")
    func performanceFixtureUsesDedicatedRoot() {
        let arguments = ["-manualTesting", "-performanceFixture"]
        let performance = LaunchConfiguration.libraryRoot(arguments: arguments)
        let manual = LaunchConfiguration.libraryRoot(arguments: ["-manualTesting"])

        #expect(LaunchConfiguration.usesPerformanceFixture(arguments: arguments))
        #expect(!LaunchConfiguration.usesPerformanceFixture(arguments: ["-performanceFixture"]))
        #expect(performance.lastPathComponent == "MuralPerformanceTests")
        #expect(performance.path != manual.path)
        #expect(performance.deletingLastPathComponent().path == manual.deletingLastPathComponent().path)
    }

    @Test("A fixture de performance e os testes de interface isolam as preferências; o uso normal e o modo manual não")
    func performanceFixtureIsolatesPreferences() {
        #expect(LaunchConfiguration.usesIsolatedPreferences(arguments: ["-manualTesting", "-performanceFixture"]))
        #expect(LaunchConfiguration.usesIsolatedPreferences(arguments: ["-uiTesting"]))
        #expect(!LaunchConfiguration.usesIsolatedPreferences(arguments: ["-manualTesting"]))
        #expect(!LaunchConfiguration.usesIsolatedPreferences(arguments: ["-performanceFixture"]))
        #expect(!LaunchConfiguration.usesIsolatedPreferences(arguments: []))
    }

    @Test("-performanceStrokes escolhe quantos traços a fixture de desempenho leva, de 0 até o teto do mural")
    func performanceStrokesFollowTheArgument() {
        #expect(LaunchConfiguration.performanceStrokes(arguments: []) == 0)
        #expect(LaunchConfiguration.performanceStrokes(arguments: ["-performanceStrokes", "500"]) == 500)
        #expect(LaunchConfiguration.performanceStrokes(arguments: ["-performanceStrokes", "-3"]) == 0)
        #expect(LaunchConfiguration.performanceStrokes(arguments: ["-performanceStrokes", "999999"]) == Board.maximumInkStrokes)
        #expect(LaunchConfiguration.performanceStrokes(arguments: ["-performanceStrokes"]) == 0, "sem o valor")
        #expect(LaunchConfiguration.performanceStrokes(arguments: ["-performanceStrokes", "muitos"]) == 0)
    }
}
