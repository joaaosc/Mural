import Foundation
import MuralKit

extension CalendarCardSize {
    /// Nome no menu "Tamanho" e na etiqueta que aparece junto do canto durante o encaixe.
    var title: String {
        switch self {
        case .small: String(localized: "Pequeno", comment: "Tamanho do cartão de evento")
        case .medium: String(localized: "Médio", comment: "Tamanho do cartão de evento")
        case .large: String(localized: "Grande", comment: "Tamanho do cartão de evento")
        }
    }

    /// Ação de acessibilidade que leva o cartão a este tamanho (a alternativa ao arrasto do canto).
    var accessibilityActionTitle: String {
        switch self {
        case .small: String(localized: "Tamanho Pequeno", comment: "Ação de acessibilidade: levar o cartão de evento ao tamanho pequeno")
        case .medium: String(localized: "Tamanho Médio", comment: "Ação de acessibilidade: levar o cartão de evento ao tamanho médio")
        case .large: String(localized: "Tamanho Grande", comment: "Ação de acessibilidade: levar o cartão de evento ao tamanho grande")
        }
    }

    /// O que o VoiceOver diz depois da troca.
    var announcement: String {
        switch self {
        case .small: String(localized: "Cartão em tamanho pequeno", comment: "Aviso falado depois de mudar o tamanho do cartão de evento")
        case .medium: String(localized: "Cartão em tamanho médio", comment: "Aviso falado depois de mudar o tamanho do cartão de evento")
        case .large: String(localized: "Cartão em tamanho grande", comment: "Aviso falado depois de mudar o tamanho do cartão de evento")
        }
    }

    /// O tamanho a gravar: o médio é o padrão e não deixa tamanho gravado (`BoardLayout.normalizedSize(_:for:)`).
    var storedSize: BoardSize? { self == .medium ? nil : size }
}
