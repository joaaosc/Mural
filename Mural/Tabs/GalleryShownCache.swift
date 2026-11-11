import MuralKit

/// Tudo de que a lista mostrada pela galeria depende. Igual à anterior, a lista não muda.
struct GalleryShownInputs: Equatable {
    var entries: [BoardLibraryEntry]
    var filter: GalleryFilter
    var openRoutes: [BoardRoute]
    var organization: LibraryOrganization
    /// Os murais que a busca da barra lateral deixa passar; `nil` sem busca.
    var matching: Set<BoardID>?

    func compute() -> [BoardLibraryEntry] {
        filter.entries(from: entries, openRoutes: openRoutes, query: "", organization: organization)
            .filter { matching?.contains($0.manifest.id) ?? true }
    }
}

/// Guarda a última lista filtrada e ordenada. O corpo da galeria roda a cada capa nova e a cada mudança de seleção; sem isto,
/// cada rodada refazia o filtro e a ordenação (com comparação de texto localizada) de todos os murais.
///
/// Não é observável de propósito: é só memória do corpo, e gravá-la não deve pedir outro corpo.
@MainActor
final class GalleryShownCache {
    private var last: (inputs: GalleryShownInputs, shown: [BoardLibraryEntry])?
    /// Quantas vezes a lista foi recalculada de verdade (para os testes).
    private(set) var computations = 0

    func shown(for inputs: GalleryShownInputs) -> [BoardLibraryEntry] {
        if let last, last.inputs == inputs { return last.shown }
        let shown = inputs.compute()
        computations += 1
        last = (inputs, shown)
        return shown
    }
}
