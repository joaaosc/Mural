import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Cartão de lugar do Mapas")
@MainActor
struct MapPlaceCardTests {
    @Test("O mapa vai de borda a borda: a largura dele é a do cartão no mural")
    func mapWidthIsTheCardWidth() throws {
        let url = try #require(URL(string: "https://maps.apple.com/place?coordinate=-23.5505,-46.6333"))
        let place = PlaceInfo(latitude: -23.5505, longitude: -46.6333, name: "Praça da Sé", address: "Praça da Sé, São Paulo")
        let item = BoardItem(
            kind: .appLink, title: "Centro", appLink: AppLinkSnapshot(app: .maps, url: url, title: "Centro", place: place))
        #expect(Double(MapPlaceCard.mapWidth) == BoardLayout.cardSize(for: item).width)
    }
}
