import MuralKit

extension CalendarCardSize {
    /// Nome no menu "Tamanho" e na etiqueta que aparece junto do canto durante o encaixe.
    var title: String {
        switch self {
        case .small: "Pequeno"
        case .medium: "Médio"
        case .large: "Grande"
        }
    }

    /// Ação de acessibilidade que leva o cartão a este tamanho (a alternativa ao arrasto do canto).
    var accessibilityActionTitle: String { "Tamanho \(title)" }

    /// O que o VoiceOver diz depois da troca.
    var announcement: String { "Cartão em tamanho \(title.lowercased())" }

    /// O tamanho a gravar: o médio é o padrão e não deixa tamanho gravado (`BoardLayout.normalizedSize(_:for:)`).
    var storedSize: BoardSize? { self == .medium ? nil : size }
}
