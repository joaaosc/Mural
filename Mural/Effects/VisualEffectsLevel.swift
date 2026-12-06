import Foundation

/// Quanto dos efeitos visuais do app a pessoa quer ver (Ajustes › Aparência). Há dois tipos de efeito: os **transitórios**, curtos e
/// disparados por uma ação (clicar, abrir uma tela, mostrar a lista), e os **de fundo**, contínuos e discretos. "Sutis" fica só com
/// os transitórios; "Reduzir movimento" desliga os dois, e a economia de energia do Mac desliga os de fundo.
///
/// Todo efeito pergunta aqui antes de tocar, para a regra ficar num lugar só.
nonisolated enum VisualEffectsLevel: String, CaseIterable, Identifiable, Sendable {
    case full
    case subtle
    case off

    /// Chave da preferência (`@AppStorage`); o valor gravado é o `rawValue`, que não muda de nome.
    static let storageKey = "visualEffectsLevel"
    static let `default` = VisualEffectsLevel.full

    var id: String { rawValue }

    var title: String {
        switch self {
        case .full: String(localized: "Completos", comment: "Nível dos efeitos visuais, nos Ajustes")
        case .subtle: String(localized: "Sutis", comment: "Nível dos efeitos visuais, nos Ajustes")
        case .off: String(localized: "Desligados", comment: "Nível dos efeitos visuais, nos Ajustes")
        }
    }

    /// Efeito curto, disparado por uma ação da pessoa.
    func allowsTransient(reduceMotion: Bool) -> Bool {
        self != .off && !reduceMotion
    }

    /// Efeito contínuo de fundo: só no nível completo, com movimento permitido e fora da economia de energia.
    func allowsAmbient(reduceMotion: Bool, lowPower: Bool) -> Bool {
        self == .full && !reduceMotion && !lowPower
    }

    /// O nível gravado; valor ausente ou desconhecido vale o padrão.
    static func stored(in defaults: UserDefaults = .standard) -> VisualEffectsLevel {
        defaults.string(forKey: storageKey).flatMap(VisualEffectsLevel.init(rawValue:)) ?? .default
    }
}
