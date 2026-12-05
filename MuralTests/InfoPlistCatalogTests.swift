import Foundation
import Testing

/// Os catálogos `InfoPlist.xcstrings` e `AppShortcuts.xcstrings` guardam uma CÓPIA em português dos textos do Info.plist e das
/// frases dos Atalhos. Para quem usa português, essa cópia passa por cima do original; o build pelo terminal não a atualiza.
/// Se alguém muda um texto no projeto ou no código e esquece o catálogo, quem usa português veria o texto antigo: estes testes
/// comparam o app pronto com o original.
@Suite("Catálogos do Info.plist e dos Atalhos iguais ao original")
struct InfoPlistCatalogTests {
    @Test("Cada texto de pt-BR.lproj/InfoPlist.strings do Buvard é igual ao do Info.plist")
    func appInfoPlistTableMatchesTheInfoPlist() throws {
        try Self.expectTableMatchesInfoPlist(of: Bundle.main)
    }

    @Test("Cada texto de pt-BR.lproj/InfoPlist.strings do Editor do Buvard é igual ao do Info.plist")
    func editorInfoPlistTableMatchesTheInfoPlist() throws {
        let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/Editor do Buvard.app", directoryHint: .isDirectory)
        try Self.expectTableMatchesInfoPlist(of: try #require(Bundle(url: url)))
    }

    @Test("As frases de pt-BR.lproj/AppShortcuts.strings são as do AppShortcutsProvider")
    func appShortcutsTableMatchesTheProvider() throws {
        let table = try Self.portugueseTable("AppShortcuts", in: Bundle.main)
        // O build grava nos metadados do App Intents as frases tiradas do código do `AppShortcutsProvider`.
        let metadataURL = try #require(
            Bundle.main.url(forResource: "extract", withExtension: "actionsdata", subdirectory: "Metadata.appintents"))
        let metadata = try JSONDecoder().decode(IntentsMetadata.self, from: Data(contentsOf: metadataURL))
        // Cada atalho vira um conjunto com o nome da primeira frase: "#!SET#!_<primeira frase>[<posição>]" → frase.
        var expected: [String: String] = [:]
        for shortcut in metadata.autoShortcuts {
            let phrases = shortcut.phraseTemplates.map(\.key)
            guard let first = phrases.first else { continue }
            for (index, phrase) in phrases.enumerated() { expected["#!SET#!_\(first)[\(index)]"] = phrase }
        }
        #expect(!expected.isEmpty, "os metadados deveriam trazer as frases dos Atalhos")
        #expect(table == expected)
    }

    private static func portugueseTable(_ name: String, in bundle: Bundle) throws -> [String: String] {
        let url = try #require(bundle.url(forResource: name, withExtension: "strings", subdirectory: nil, localization: "pt-BR"))
        return try #require(NSDictionary(contentsOf: url) as? [String: String])
    }

    private static func expectTableMatchesInfoPlist(of bundle: Bundle) throws {
        let table = try portugueseTable("InfoPlist", in: bundle)
        let info = try #require(bundle.infoDictionary)
        #expect(!table.isEmpty)
        let allTexts = strings(in: info)
        for (key, value) in table {
            if let original = info[key] as? String {
                #expect(value == original, "\(key): o catálogo diz «\(value)», o Info.plist diz «\(original)»")
            } else {
                // Nomes de tipos e de documentos: a chave é o próprio texto, que tem de continuar no Info.plist.
                #expect(key == value && allTexts.contains(key), "«\(key)» não está mais no Info.plist")
            }
        }
    }

    /// Todos os textos do Info.plist, inclusive os de dentro das listas de tipos e de documentos.
    private static func strings(in value: Any) -> Set<String> {
        switch value {
        case let text as String: [text]
        case let array as [Any]: array.reduce(into: []) { $0.formUnion(strings(in: $1)) }
        case let dictionary as [String: Any]: dictionary.values.reduce(into: []) { $0.formUnion(strings(in: $1)) }
        default: []
        }
    }
}

/// O pedaço dos metadados do App Intents (`Metadata.appintents/extract.actionsdata`) com as frases dos Atalhos.
private struct IntentsMetadata: Decodable {
    struct Shortcut: Decodable {
        struct Phrase: Decodable { let key: String }
        let phraseTemplates: [Phrase]
    }

    let autoShortcuts: [Shortcut]
}
