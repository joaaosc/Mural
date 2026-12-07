import Foundation
import Observation

/// O estado da tela de boas-vindas: a página atual e o que cada saída (pular ou concluir) grava.
@MainActor
@Observable
final class WelcomeModel {
    let pages = WelcomePage.allCases

    private(set) var index: Int

    @ObservationIgnored private let defaults: UserDefaults

    /// - Parameter defaults: as preferências onde "já viu" é gravado (as do app; um domínio próprio nos testes).
    init(defaults: UserDefaults = .standard, startingAt page: WelcomePage = .gather) {
        self.defaults = defaults
        index = page.rawValue
    }

    var page: WelcomePage { pages[index] }
    var isFirstPage: Bool { index == 0 }
    var isLastPage: Bool { index == pages.count - 1 }

    /// O botão principal diz "Começar" na última página.
    var continueTitle: String { isLastPage ? String(localized: "Começar") : String(localized: "Continuar") }

    /// Vai à página seguinte; `false` (sem mudar nada) na última.
    @discardableResult
    func goToNextPage() -> Bool {
        guard !isLastPage else { return false }
        index += 1
        return true
    }

    /// Volta uma página; `false` (sem mudar nada) na primeira.
    @discardableResult
    func goToPreviousPage() -> Bool {
        guard !isFirstPage else { return false }
        index -= 1
        return true
    }

    /// O botão principal: avança, ou, na última página, conclui.
    /// - Returns: `true` quando a tela terminou e deve fechar.
    func continueOrFinish() -> Bool {
        if goToNextPage() { return false }
        finish()
        return true
    }

    /// "Pular" e Esc: a tela não volta a aparecer sozinha.
    func skip() {
        WelcomePolicy.markSeen(in: defaults)
    }

    /// "Começar", na última página.
    func finish() {
        WelcomePolicy.markSeen(in: defaults)
    }
}
