import Foundation
import MuralKit

/// Quais murais a galeria mostra. Vem do cabeçalho clicado na barra lateral; clicar de novo no mesmo cabeçalho volta a
/// "Todos os murais".
enum GalleryFilter: Equatable, Hashable {
    case all
    case favorites
    case open
    case folder(UUID)

    /// O filtro que o cabeçalho de uma seção escolhe; `nil` nas seções que não filtram (recentes, outros, resultados), em que o
    /// clique só recolhe ou expande.
    init?(section: SidebarSections.Kind) {
        switch section {
        case .open: self = .open
        case .favorites: self = .favorites
        case .folder(let folder): self = .folder(folder.id)
        case .recent, .others, .results: return nil
        }
    }

    /// O título do cabeçalho da galeria. Uma pasta apagada enquanto filtrava volta a "Todos os murais".
    func title(in organization: LibraryOrganization) -> String {
        switch self {
        case .all: String(localized: "Todos os murais", comment: "Filtro da galeria para todos os murais")
        case .favorites: String(localized: "Favoritos", comment: "Filtro da galeria para os murais favoritos")
        case .open: String(localized: "Murais abertos", comment: "Filtro da galeria para os murais em abas abertas")
        case .folder(let id):
            organization.folder(withID: id)?.name ?? String(localized: "Todos os murais", comment: "Filtro da galeria para todos os murais")
        }
    }

    /// Os murais que o filtro e a busca deixam passar, do atualizado há menos tempo ao mais antigo (empate pelo nome), como a
    /// galeria os mostra.
    /// - Parameters:
    ///   - entries: os murais da biblioteca.
    ///   - openRoutes: as rotas das abas abertas.
    ///   - query: o texto da busca da barra lateral; em branco, não há busca.
    func entries(
        from entries: [BoardLibraryEntry], openRoutes: [BoardRoute], query: String, organization: LibraryOrganization
    ) -> [BoardLibraryEntry] {
        let filtered: [BoardLibraryEntry]
        switch self {
        case .all:
            filtered = entries
        case .favorites:
            filtered = entries.filter { organization.isFavorite($0.manifest.id) }
        case .open:
            filtered = entries.filter { openRoutes.contains($0.route) }
        case .folder(let id):
            // A pasta que sumiu não esconde tudo: vale como "Todos".
            if let folder = organization.folder(withID: id) {
                filtered = entries.filter { folder.boardIDs.contains($0.manifest.id) }
            } else {
                filtered = entries
            }
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = trimmed.isEmpty ? filtered : filtered.filter { $0.manifest.name.localizedStandardContains(trimmed) }
        return matches.sorted { lhs, rhs in
            if lhs.manifest.updatedAt != rhs.manifest.updatedAt { return lhs.manifest.updatedAt > rhs.manifest.updatedAt }
            return lhs.manifest.name.localizedStandardCompare(rhs.manifest.name) == .orderedAscending
        }
    }

    /// O índice do mural seguinte ao andar pelas setas: na grade, ↑ e ↓ pulam uma linha inteira; na lista e com ← →, um por
    /// vez. Fica no lugar ao bater numa borda. Sem seleção, qualquer seta escolhe o primeiro.
    static func index(after current: Int?, moving direction: Direction, count: Int, columns: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current else { return 0 }
        let step: Int
        switch direction {
        case .left: step = -1
        case .right: step = 1
        case .up: step = -max(columns, 1)
        case .down: step = max(columns, 1)
        }
        let next = current + step
        return (0..<count).contains(next) ? next : current
    }

    enum Direction {
        case left, right, up, down
    }

    /// Quantas colunas a grade adaptável cabe na largura: a mesma conta da `GridItem(.adaptive(minimum:))`.
    static func columns(width: CGFloat, minimum: CGFloat, spacing: CGFloat) -> Int {
        guard width > 0 else { return 1 }
        return max(Int((width + spacing) / (minimum + spacing)), 1)
    }
}
