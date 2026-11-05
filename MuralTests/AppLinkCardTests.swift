import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Cartão de app: rótulo e valor")
@MainActor
struct AppLinkCardTests {
    private func item(_ text: String, title: String? = nil) throws -> BoardItem {
        let url = try #require(URL(string: text))
        let snapshot = try #require(AppLinkClassifier.classify(url, title: title)).snapshot
        return BoardItem(kind: .appLink, title: snapshot.displayName, appLink: snapshot)
    }

    @Test("Notas: o título é o rótulo e o valor diz o app")
    func notes() throws {
        let item = try item("applenotes://showNote?identifier=ABC", title: "Lista de compras")
        #expect(item.title == "Lista de compras")
        #expect(CardAccessibilityValue.text(for: item) == "Notas")
    }

    @Test("Mapas: o valor traz o endereço")
    func maps() throws {
        let item = try item("https://maps.apple.com/place?coordinate=-23.5505,-46.6333&name=Centro&address=S%C3%A3o%20Paulo")
        #expect(item.title == "Centro")
        #expect(CardAccessibilityValue.text(for: item) == "Mapas, São Paulo")
    }

    @Test("Atalhos: o valor diz o app")
    func shortcuts() throws {
        let item = try item("shortcuts://run-shortcut?name=Resumo")
        #expect(item.title == "Resumo")
        #expect(CardAccessibilityValue.text(for: item) == "Atalhos")
    }
}
