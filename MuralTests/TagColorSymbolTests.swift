import AppKit
import MuralKit
import Testing

@testable import Mural

@Suite("Símbolo de cada cor")
@MainActor
struct TagColorSymbolTests {
    @Test("Cada cor tem um símbolo próprio, e todos existem no sistema")
    func symbolsAreDistinctAndExist() {
        let names = TagColor.allCases.map(\.symbolName)
        #expect(Set(names).count == TagColor.allCases.count)
        for name in names {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name) não existe")
        }
    }
}
