import Foundation

/// A regra de quando a tela de boas-vindas aparece sozinha. Fica numa função pura, com as preferências e o modo de execução por
/// parâmetro, para os testes cobrirem cada caso sem abrir janela.
enum WelcomePolicy {
    /// Chave (nas preferências do app) que guarda que a pessoa já viu a tela: gravada ao pular ou concluir.
    static let hasSeenKey = "hasSeenWelcome"

    /// Aparece uma vez, na primeira abertura depois da instalação. Nunca em modo de teste (os testes de interface usam as
    /// preferências reais do app e quebrariam todos com uma folha na frente) e nunca por cima de outra folha da janela.
    static func shouldPresentOnLaunch(defaults: UserDefaults, isTesting: Bool, isAnotherSheetPresented: Bool) -> Bool {
        guard !isTesting, !isAnotherSheetPresented else { return false }
        return !hasSeen(in: defaults)
    }

    /// Se a pessoa já viu a tela. Sem a chave, não viu. Um valor de tipo estranho (a chave existe, mas não é nem número nem
    /// texto) vale como "já viu": "não consegui ler" não é "não existe", e insistir a cada abertura é pior que esperar a pessoa
    /// pedir a tela pelo menu Ajuda. Texto como "NO" (de um argumento de lançamento) é lido como a preferência.
    static func hasSeen(in defaults: UserDefaults) -> Bool {
        guard let stored = defaults.object(forKey: hasSeenKey) else { return false }
        guard stored is NSNumber || stored is String else { return true }
        return defaults.bool(forKey: hasSeenKey)
    }

    static func markSeen(in defaults: UserDefaults) {
        defaults.set(true, forKey: hasSeenKey)
    }

    /// Testes de interface, perfis manuais e testes de unidade (o app hospeda o alvo `MuralTests`).
    static var isRunningTests: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return LaunchConfiguration.isUITesting || arguments.contains("-manualTesting")
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}
