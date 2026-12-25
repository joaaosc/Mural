import Foundation

/// Os três tamanhos que a pessoa escolhe pelo menu de contexto em cartões sem alças de redimensionar: Normal (o padrão do tipo),
/// Grande e Extra. Cada passo mantém a proporção do padrão, em pontos inteiros.
public enum CardSizeStep: Int, CaseIterable, Sendable {
    case normal
    case large
    case extraLarge

    /// Quantas vezes o lado do padrão: 1, 1,25 e 1,5.
    var factor: Double {
        switch self {
        case .normal: 1
        case .large: 1.25
        case .extraLarge: 1.5
        }
    }
}

extension BoardLayout {
    /// Se o cartão muda de tamanho só pelos passos de `CardSizeStep` (menu de contexto, sem alças): nota, checklist, PDF, link da web,
    /// livro, música, tabela e o cartão de app de Livros. Fica de fora de `isResizable(_:)` de propósito, porque a tela desenha alças
    /// para tudo o que é redimensionável.
    public static func supportsSizeSteps(_ item: BoardItem) -> Bool {
        switch item.kind {
        case .text, .checklist, .pdf, .link, .book, .music, .table: true
        case .appLink: item.appLink?.app == .books
        default: false
        }
    }

    /// O tamanho do cartão em um passo: o padrão dele multiplicado pelo fator, arredondado para pontos inteiros.
    public static func size(of step: CardSizeStep, for item: BoardItem) -> BoardSize {
        let standard = cardSize(for: item)
        return BoardSize(width: (standard.width * step.factor).rounded(), height: (standard.height * step.factor).rounded())
    }

    /// O passo em que o cartão está. Um tamanho guardado que não é exatamente um dos passos (mural editado por fora ou de outra
    /// versão) vale como Normal, só neste cartão.
    public static func sizeStep(of item: BoardItem) -> CardSizeStep {
        guard let stored = item.size else { return .normal }
        return CardSizeStep.allCases.first { size(of: $0, for: item) == stored } ?? .normal
    }

    /// O passo marcado no menu Tamanho: `nil` quando o tamanho guardado não é exatamente um dos passos. Assim nenhum item fica
    /// marcado e escolher Normal conta como mudança (grava `size = nil`); com Normal marcado à força, o menu não avisaria nada e o
    /// valor inexato ficaria no cartão, mantendo o mural no formato que o exige.
    public static func exactSizeStep(of item: BoardItem) -> CardSizeStep? {
        guard let stored = item.size else { return .normal }
        return CardSizeStep.allCases.first { size(of: $0, for: item) == stored }
    }
}
