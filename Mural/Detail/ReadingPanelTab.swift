import Foundation

/// As abas do painel de leitura. A de destaques virá depois, sobre o mesmo painel.
enum ReadingPanelTab: String, CaseIterable, Identifiable, Sendable {
    case outline
    case search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .outline: "Sumário"
        case .search: "Busca"
        }
    }

    var symbol: String {
        switch self {
        case .outline: "list.bullet.indent"
        case .search: "magnifyingglass"
        }
    }

    /// `reading-panel-tab-outline` e `reading-panel-tab-search`.
    var identifier: String { "reading-panel-tab-\(rawValue)" }
}
