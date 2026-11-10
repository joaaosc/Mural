import Foundation
import Testing

@testable import Mural

@Suite("Tela de boas-vindas")
@MainActor
struct WelcomeModelTests {
    /// Preferências isoladas: nunca as do app.
    private func makeDefaults() -> (defaults: UserDefaults, cleanup: () -> Void) {
        let name = "WelcomeModelTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    // MARK: Quando aparece

    @Test("Na primeira abertura aparece")
    func appearsOnFirstLaunch() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        #expect(WelcomePolicy.shouldPresentOnLaunch(defaults: defaults, isTesting: false, isAnotherSheetPresented: false))
    }

    @Test("Depois de pular não aparece mais")
    func doesNotAppearAfterSkipping() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        WelcomeModel(defaults: defaults).skip()
        #expect(defaults.bool(forKey: WelcomePolicy.hasSeenKey))
        #expect(!WelcomePolicy.shouldPresentOnLaunch(defaults: defaults, isTesting: false, isAnotherSheetPresented: false))
    }

    @Test("Depois de concluir não aparece mais")
    func doesNotAppearAfterFinishing() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        let model = WelcomeModel(defaults: defaults, startingAt: .privacy)
        #expect(model.continueOrFinish())
        #expect(defaults.bool(forKey: WelcomePolicy.hasSeenKey))
        #expect(!WelcomePolicy.shouldPresentOnLaunch(defaults: defaults, isTesting: false, isAnotherSheetPresented: false))
    }

    @Test("Em modo de teste nunca aparece sozinha, mesmo sem a preferência")
    func neverAppearsWhileTesting() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        #expect(!WelcomePolicy.shouldPresentOnLaunch(defaults: defaults, isTesting: true, isAnotherSheetPresented: false))
        // O alvo de testes roda dentro do app: o próprio modo de execução tem de se reconhecer como teste.
        #expect(WelcomePolicy.isRunningTests)
    }

    @Test("Nunca aparece por cima de outra folha")
    func neverAppearsOverAnotherSheet() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        #expect(!WelcomePolicy.shouldPresentOnLaunch(defaults: defaults, isTesting: false, isAnotherSheetPresented: true))
    }

    @Test("Preferência ilegível não faz a tela insistir; texto de argumento de lançamento é lido")
    func unreadablePreference() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        defaults.set(["não", "é", "um", "booleano"], forKey: WelcomePolicy.hasSeenKey)
        #expect(WelcomePolicy.hasSeen(in: defaults))
        #expect(!WelcomePolicy.shouldPresentOnLaunch(defaults: defaults, isTesting: false, isAnotherSheetPresented: false))

        defaults.set("NO", forKey: WelcomePolicy.hasSeenKey)
        #expect(!WelcomePolicy.hasSeen(in: defaults), "`-hasSeenWelcome NO` chega como texto")
        defaults.set("YES", forKey: WelcomePolicy.hasSeenKey)
        #expect(WelcomePolicy.hasSeen(in: defaults))
    }

    // MARK: Navegação

    @Test("São cinco páginas, numeradas de 1 a 5, cada uma com título e frase")
    func pages() {
        #expect(WelcomePage.allCases.count == 5)
        #expect(WelcomePage.allCases.map(\.number) == [1, 2, 3, 4, 5])
        #expect(Set(WelcomePage.allCases.map(\.title)).count == 5)
        #expect(WelcomePage.allCases.allSatisfy { !$0.summary.isEmpty })
    }

    @Test("Avançar e voltar param nos limites")
    func navigationLimits() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        let model = WelcomeModel(defaults: defaults)
        #expect(model.isFirstPage)
        #expect(!model.goToPreviousPage(), "na primeira página não há para onde voltar")
        #expect(model.index == 0)

        for expected in 1...4 {
            #expect(model.goToNextPage())
            #expect(model.index == expected)
        }
        #expect(model.isLastPage)
        #expect(!model.goToNextPage(), "na última página não há para onde avançar")
        #expect(model.index == 4)
        #expect(model.goToPreviousPage())
        #expect(model.index == 3)
        #expect(!model.isLastPage)
    }

    @Test("O botão principal diz Começar só na última página e só ali conclui")
    func continueButton() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        let model = WelcomeModel(defaults: defaults)
        for _ in 0..<4 {
            #expect(model.continueTitle == "Continuar")
            #expect(!model.continueOrFinish(), "antes da última página só avança")
            #expect(!defaults.bool(forKey: WelcomePolicy.hasSeenKey), "avançar não grava nada")
        }
        #expect(model.isLastPage)
        #expect(model.continueTitle == "Começar")
        #expect(model.continueOrFinish())
        #expect(defaults.bool(forKey: WelcomePolicy.hasSeenKey))
    }

    @Test("Reabrir pelo menu começa do início e não desfaz o que já foi gravado")
    func reopening() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        WelcomeModel(defaults: defaults).skip()
        let reopened = WelcomeModel(defaults: defaults)
        #expect(reopened.page == .gather)
        reopened.skip()
        #expect(WelcomePolicy.hasSeen(in: defaults))
    }

    @Test("O pedido do menu é entregue uma vez só")
    func requestIsTakenOnce() {
        let requests = WelcomeRequests()
        #expect(!requests.take())
        requests.request()
        #expect(requests.isPending)
        #expect(requests.take())
        #expect(!requests.take())
    }
}
