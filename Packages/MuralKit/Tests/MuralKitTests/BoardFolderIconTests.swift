import Foundation
import Testing

@testable import MuralKit

@Suite("Ícone e cor automática da pasta de murais")
struct BoardFolderIconTests {
    private func decode(_ json: String) throws -> LibraryOrganization {
        try JSONDecoder().decode(LibraryOrganization.self, from: Data(json.utf8))
    }

    private func encode(_ value: LibraryOrganization) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    @Test("Emoji: um caractere de emoji vale; bandeira, tom de pele e família com ZWJ também")
    func validEmoji() {
        for text in ["🎓", "🇧🇷", "👍🏽", "👨‍👩‍👧‍👦", "❤️", "1️⃣"] {
            #expect(BoardFolderIcon(emoji: text) == .emoji(text), "\(text)")
        }
    }

    @Test("Emoji: dígito, texto comum, vários caracteres e vazio não valem")
    func invalidEmoji() {
        for text in ["1", "a", "#", "©", "ab", "🎓🎓", "", " ", "oi 🎓"] {
            #expect(BoardFolderIcon(emoji: text) == nil, "\(text)")
        }
    }

    @Test("Símbolo: 1 a 64 caracteres de a-z, 0-9 e ponto")
    func symbolNames() {
        #expect(BoardFolderIcon(symbol: "star.fill") == .symbol("star.fill"))
        #expect(BoardFolderIcon(symbol: "") == nil)
        #expect(BoardFolderIcon(symbol: "Star.fill") == nil)
        #expect(BoardFolderIcon(symbol: "star fill") == nil)
        #expect(BoardFolderIcon(symbol: "../x") == nil)
        #expect(BoardFolderIcon(symbol: String(repeating: "a", count: 64)) != nil)
        #expect(BoardFolderIcon(symbol: String(repeating: "a", count: 65)) == nil)
    }

    @Test("Ida e volta com cor nil, símbolo e emoji; chaves ausentes quando nil")
    func roundTrip() throws {
        let (a, plain) = LibraryOrganization.empty.addingFolder(named: "Comum")
        let (b, symbol) = a.addingFolder(named: "Símbolo", color: .red, icon: .symbol("star.fill"))
        let (c, emoji) = b.addingFolder(named: "Emoji", icon: BoardFolderIcon(emoji: "🎓"))
        let json = try encode(c)
        #expect(try decode(json) == c)
        #expect(plain.color == nil && plain.icon == nil)
        #expect(json.contains(#""icon":{"symbol":"star.fill"}"#))
        #expect(json.contains(#""icon":{"emoji":"🎓"}"#))
        #expect(c.folder(withID: symbol.id)?.color == .red)
        #expect(c.folder(withID: emoji.id)?.color == nil)
        // A pasta comum não grava nem `color` nem `icon`.
        let plainOnly = try encode(a)
        #expect(!plainOnly.contains("color") && !plainOnly.contains("icon"))
    }

    @Test("Arquivo antigo (com cor, sem ícone) lê igual e regrava os mesmos bytes")
    func oldFileKeepsBytes() throws {
        let id = UUID()
        let old = try encode(LibraryOrganization(folders: [BoardFolder(id: id, name: "Obra", color: .blue)]))
        #expect(old.contains(#""color":"blue""#))
        let read = try decode(old)
        #expect(read.folder(withID: id)?.color == .blue)
        #expect(read.folder(withID: id)?.icon == nil)
        #expect(try encode(read) == old)
    }

    @Test("Ícone inválido no arquivo vira nil e o resto da organização fica")
    func invalidIconBecomesNil() throws {
        let one = UUID()
        let two = UUID()
        let json = """
            {"schemaVersion":1,"favorites":[],"collapsedSections":[],"folders":[
            {"id":"\(one)","name":"A","color":"green","boardIDs":[],"icon":{"symbol":"../etc"}},
            {"id":"\(two)","name":"B","boardIDs":[],"icon":{"emoji":"abc"}}]}
            """
        let read = try decode(json)
        #expect(read.folders.count == 2)
        #expect(read.folder(withID: one)?.icon == nil)
        #expect(read.folder(withID: one)?.color == .green)
        #expect(read.folder(withID: two)?.icon == nil)
        #expect(read.folder(withID: two)?.color == nil)
    }

    @Test("Editar nome, cor e ícone de uma vez; recolorir para nil")
    func editing() {
        let (made, folder) = LibraryOrganization.empty.addingFolder(named: "Casa", color: .orange)
        let edited = made.editingFolder(folder.id, name: "  Obra ", color: nil, icon: .symbol("hammer.fill"))
        #expect(edited.folder(withID: folder.id)?.name == "Obra")
        #expect(edited.folder(withID: folder.id)?.color == nil)
        #expect(edited.folder(withID: folder.id)?.icon == .symbol("hammer.fill"))
        #expect(made.recoloringFolder(folder.id, to: nil).folder(withID: folder.id)?.color == nil)
        #expect(made.editingFolder(UUID(), name: "Z", color: .red, icon: nil) == made)
    }
}
