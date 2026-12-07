import Foundation

/// As cinco páginas da tela de boas-vindas, na ordem em que aparecem.
enum WelcomePage: Int, CaseIterable, Identifiable {
    case gather, organize, read, draw, privacy

    var id: Int { rawValue }

    /// O número da página para a pessoa (1 a 5): vai nos rótulos de acessibilidade e nos identificadores das demonstrações.
    var number: Int { rawValue + 1 }

    var title: String {
        switch self {
        case .gather: String(localized: "Junte tudo")
        case .organize: String(localized: "Organize do seu jeito")
        case .read: String(localized: "Leia com conforto")
        case .draw: String(localized: "Desenhe e ligue as ideias")
        case .privacy: String(localized: "Seus murais são seus")
        }
    }

    /// Uma frase só, que também diz o que fazer na demonstração.
    var summary: String {
        switch self {
        case .gather: String(localized: "Textos, links e notas adesivas viram cartões. Arraste os cartões daqui para onde quiser.")
        case .organize:
            String(
                localized: """
                    Arraste um cartão até a pasta e solte para guardá-lo. \
                    Passe o ponteiro na pasta para espiar o que há dentro.
                    """
            )
        case .read: String(localized: "As notas longas abrem numa página de leitura. Aumente o texto e a coluna acompanha.")
        case .draw: String(localized: "Ligue cartões com setas e escreva à mão livre direto no mural.")
        case .privacy: String(localized: "Murais no Mac, sincronização pelo iCloud e conteúdo de serviços online.")
        }
    }
}
