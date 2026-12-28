import Foundation

/// As quatro páginas da tela de boas-vindas, na ordem em que aparecem.
///
/// Cada página destaca um ponto em que o Buvard vai além de um quadro infinito genérico — organização com prévia,
/// dados vivos que viram gráfico, leitura confortável com parágrafos recolhíveis e privacidade local no Mac —
/// sempre com uma demonstração interativa em memória.
enum WelcomePage: Int, CaseIterable, Identifiable, Sendable {
    case workspace, data, read, local

    var id: Int { rawValue }

    /// O número da página para a pessoa (1 a 4): vai nos rótulos de acessibilidade e nos identificadores das demonstrações.
    var number: Int { rawValue + 1 }

    var symbol: String {
        switch self {
        case .workspace: "rectangle.3.group"
        case .data: "chart.bar.xaxis"
        case .read: "book.pages"
        case .local: "macbook"
        }
    }

    var title: String {
        switch self {
        case .workspace: String(localized: "Organize sem virar bagunça", comment: "Título da 1ª página das boas-vindas")
        case .data: String(localized: "Da planilha ao gráfico em um clique", comment: "Título da 2ª página das boas-vindas")
        case .read: String(localized: "Um mural que vira sala de leitura", comment: "Título da 3ª página das boas-vindas")
        case .local: String(localized: "Seus murais ficam no Mac", comment: "Título da 4ª página das boas-vindas")
        }
    }

    /// Frase curta que explica o diferencial e convida a pessoa a testar a demonstração.
    var summary: String {
        switch self {
        case .workspace:
            String(
                localized:
                    "Arraste cartões até a pasta para guardar, passe o ponteiro para espiar, mova as setas ou risque à mão livre.",
                comment: "Resumo da 1ª página das boas-vindas")
        case .data:
            String(
                localized: "Cole do Excel ou Numbers e alterne entre tabela e gráfico nativo sem perder nenhum dado.",
                comment: "Resumo da 2ª página das boas-vindas")
        case .read:
            String(
                localized:
                    "Notas longas, PDFs e livros abrem numa página calma. Recolha parágrafos ou ajuste o tamanho do texto.",
                comment: "Resumo da 3ª página das boas-vindas")
        case .local:
            String(
                localized:
                    "Offline, sem conta nem assinatura. Exporte cópias .buvard, ache tudo com ⌥⌘F e escolha um tema acima.",
                comment: "Resumo da 4ª página das boas-vindas")
        }
    }
}
