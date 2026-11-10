import Foundation

/// As cinco páginas da tela de boas-vindas, na ordem em que aparecem.
enum WelcomePage: Int, CaseIterable, Identifiable {
    case gather, organize, read, draw, privacy

    var id: Int { rawValue }

    /// O número da página para a pessoa (1 a 5): vai nos rótulos de acessibilidade e nos identificadores das demonstrações.
    var number: Int { rawValue + 1 }

    var title: String {
        switch self {
        case .gather: "Junte tudo"
        case .organize: "Organize do seu jeito"
        case .read: "Leia com conforto"
        case .draw: "Desenhe e ligue as ideias"
        case .privacy: "Seus murais são seus"
        }
    }

    /// Uma frase só, que também diz o que fazer na demonstração.
    var summary: String {
        switch self {
        case .gather: "Textos, links e post-its viram cartões. Arraste os cartões daqui para onde quiser."
        case .organize:
            "Segure um cartão sobre a pasta por um instante e solte para guardá-lo. Passe o ponteiro na pasta para espiar o que há dentro."
        case .read: "As notas longas abrem numa página de leitura. Aumente o texto e a coluna acompanha."
        case .draw: "Ligue cartões com setas e escreva à mão livre direto no mural."
        case .privacy: "Tudo fica no seu Mac, e o resto só acontece com a sua permissão."
        }
    }
}
