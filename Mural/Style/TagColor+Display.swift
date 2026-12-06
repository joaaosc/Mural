import AppKit
import MuralKit
import SwiftUI

extension TagColor {
    /// Nome da cor para o menu e a acessibilidade.
    var displayName: String {
        switch self {
        case .red: String(localized: "Vermelho", comment: "Nome da cor de uma etiqueta de cartão")
        case .orange: String(localized: "Laranja", comment: "Nome da cor de uma etiqueta de cartão")
        case .yellow: String(localized: "Amarelo", comment: "Nome da cor de uma etiqueta de cartão")
        case .green: String(localized: "Verde", comment: "Nome da cor de uma etiqueta de cartão")
        case .blue: String(localized: "Azul", comment: "Nome da cor de uma etiqueta de cartão")
        case .purple: String(localized: "Roxo", comment: "Nome da cor de uma etiqueta de cartão")
        case .gray: String(localized: "Cinza", comment: "Nome da cor de uma etiqueta de cartão")
        }
    }

    /// Um símbolo por cor, para "Diferenciar sem cor": a cor deixa de ser a única informação.
    var symbolName: String {
        switch self {
        case .red: "heart.fill"
        case .orange: "triangle.fill"
        case .yellow: "star.fill"
        case .green: "leaf.fill"
        case .blue: "drop.fill"
        case .purple: "diamond.fill"
        case .gray: "square.fill"
        }
    }

    /// Cor do sistema, que acompanha o modo claro e o escuro.
    var color: Color {
        switch self {
        case .red: Color(nsColor: .systemRed)
        case .orange: Color(nsColor: .systemOrange)
        case .yellow: Color(nsColor: .systemYellow)
        case .green: Color(nsColor: .systemGreen)
        case .blue: Color(nsColor: .systemBlue)
        case .purple: Color(nsColor: .systemPurple)
        case .gray: Color(nsColor: .systemGray)
        }
    }
}
