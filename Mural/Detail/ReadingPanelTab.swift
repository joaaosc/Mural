import Foundation

/// As abas do painel de leitura.
enum ReadingPanelTab: String, CaseIterable, Identifiable, Sendable {
    case outline
    case search
    case highlights

    var id: String { rawValue }

    var title: String {
        switch self {
        case .outline: String(localized: "Sumário", comment: "Aba do painel de leitura")
        case .search: String(localized: "Busca", comment: "Aba do painel de leitura")
        case .highlights: String(localized: "Destaques", comment: "Aba do painel de leitura")
        }
    }

    var symbol: String {
        switch self {
        case .outline: "list.bullet.indent"
        case .search: "magnifyingglass"
        case .highlights: "highlighter"
        }
    }

    /// `reading-panel-tab-outline`, `reading-panel-tab-search` e `reading-panel-tab-highlights`.
    var identifier: String { "reading-panel-tab-\(rawValue)" }
}
