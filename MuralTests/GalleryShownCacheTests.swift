import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Lista mostrada pela galeria, em cache")
@MainActor
struct GalleryShownCacheTests {
    private let now = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private func entry(_ name: String, hoursAgo: Double) -> BoardLibraryEntry {
        let id = BoardID()
        return BoardLibraryEntry(
            manifest: BoardManifest(id: id, name: name, updatedAt: now.addingTimeInterval(-hoursAgo * 3_600)),
            route: .saved(id))
    }

    private func inputs(
        _ entries: [BoardLibraryEntry], filter: GalleryFilter = .all, matching: Set<BoardID>? = nil
    ) -> GalleryShownInputs {
        GalleryShownInputs(entries: entries, filter: filter, openRoutes: [], organization: .empty, matching: matching)
    }

    @Test("O resultado é o de sempre: filtro, busca e ordem")
    func matchesTheDirectComputation() {
        let casa = entry("Casa", hoursAgo: 5)
        let viagem = entry("Viagem", hoursAgo: 1)
        let beta = entry("Beta", hoursAgo: 3)
        let all = [casa, viagem, beta]
        let cache = GalleryShownCache()

        #expect(cache.shown(for: inputs(all)).map(\.manifest.name) == ["Viagem", "Beta", "Casa"])
        let matching: Set<BoardID> = [casa.manifest.id, beta.manifest.id]
        #expect(cache.shown(for: inputs(all, matching: matching)).map(\.manifest.name) == ["Beta", "Casa"])
        let direct = GalleryFilter.all.entries(from: all, openRoutes: [], query: "", organization: .empty)
            .filter { matching.contains($0.manifest.id) }
        #expect(cache.shown(for: inputs(all, matching: matching)) == direct)
    }

    @Test("Entrada igual não recalcula; entrada diferente recalcula")
    func recomputesOnlyWhenInputsChange() {
        let all = [entry("Casa", hoursAgo: 5), entry("Viagem", hoursAgo: 1)]
        let cache = GalleryShownCache()

        _ = cache.shown(for: inputs(all))
        _ = cache.shown(for: inputs(all))
        _ = cache.shown(for: inputs(all))
        #expect(cache.computations == 1)

        let more = all + [entry("Nova", hoursAgo: 0)]
        #expect(cache.shown(for: inputs(more)).map(\.manifest.name) == ["Nova", "Viagem", "Casa"])
        #expect(cache.computations == 2)

        _ = cache.shown(for: inputs(more, filter: .favorites))
        #expect(cache.computations == 3)
    }
}
