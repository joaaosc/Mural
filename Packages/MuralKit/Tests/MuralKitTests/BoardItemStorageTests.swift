import Foundation
import Testing

@testable import MuralKit

@Suite("Cartão na memória")
struct BoardItemStorageTests {
    /// A lista do mural guarda cada cartão por inteiro: com 2 000 cartões, cada 1 KB a mais no cartão são 2 MB a mais em cada
    /// cópia da lista (a do mural, a do cache da raiz, a feita ao editar).
    @Test("Um cartão ocupa até 512 bytes na lista: os dados de um tipo só ficam fora da linha")
    func itemStrideStaysSmall() {
        #expect(MemoryLayout<BoardItem>.stride <= 512)
    }

    @Test("Mudar o link de uma cópia não muda o original, e cartões iguais com caixas diferentes são iguais")
    func boxedFieldsKeepValueSemantics() throws {
        let url = try #require(URL(string: "https://example.com"))
        let original = BoardItem(kind: .link, title: "a", link: LinkInfo(url: url))
        var copy = original
        copy.link?.summary = "mudou"
        #expect(original.link?.summary == nil)
        #expect(copy.link?.summary == "mudou")
        #expect(copy != original)

        let twin = BoardItem(id: original.id, kind: .link, title: "a", createdAt: original.createdAt, link: LinkInfo(url: url))
        #expect(twin == original)
        #expect(twin.hashValue == original.hashValue)

        copy.link = nil
        #expect(copy.link == nil)
        #expect(copy == BoardItem(id: original.id, kind: .link, title: "a", createdAt: original.createdAt))
    }
}
