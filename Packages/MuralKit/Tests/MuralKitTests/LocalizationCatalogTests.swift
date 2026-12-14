import Foundation
import Testing

/// Lê os catálogos de textos do repositório (app, Editor, Info.plist, frases dos Atalhos e pacotes) e confere as traduções.
/// Mora no pacote porque o teste do pacote roda fora da App Sandbox: hospedado no app, a leitura do repositório seria barrada.
@Suite("Traduções dos catálogos")
struct LocalizationCatalogTests {
    /// Os quatro idiomas traduzidos; a origem de todos os catálogos é pt-BR.
    private static let translatedLanguages = ["en", "es", "de", "fr"]

    @Test("Todo texto dos catálogos tem tradução nos quatro idiomas e nada está novo ou obsoleto")
    func catalogsAreFullyTranslated() throws {
        // Este arquivo fica em <raiz>/Packages/MuralKit/Tests/MuralKitTests: cinco componentes acima está a raiz do repositório.
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        var catalogs: [URL] = []
        for folder in ["Mural", "Editor", "Packages"] {
            // Pastas ocultas ficam de fora: é onde mora o `.build` dos pacotes.
            let files = FileManager.default.enumerator(
                at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            catalogs += (files?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "xcstrings" }
        }
        // App (textos, Info.plist e Atalhos), Editor (textos e Info.plist) e os dois catálogos dos pacotes (`MuralKit` e `MuralEditorKit`).
        #expect(catalogs.count == 7, "os 7 catálogos precisam estar no disco: \(catalogs.map(\.lastPathComponent))")

        for url in catalogs {
            let name = url.path.replacingOccurrences(of: root.path + "/", with: "")
            let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
            #expect(catalog.sourceLanguage == "pt-BR", "\(name): a origem tem de ser pt-BR")
            for (key, entry) in catalog.strings where entry.shouldTranslate != false && Self.needsTranslation(key) {
                #expect(entry.extractionState != "stale", "\(name): «\(key)» não existe mais no código")
                for language in Self.translatedLanguages {
                    let localization = entry.localizations?[language]
                    let states = localization?.states ?? []
                    #expect(
                        !states.isEmpty && !states.contains("new") && !states.contains("stale"),
                        "\(name): «\(key)» sem tradução em \(language)")
                    #expect(
                        localization?.hasEmptyValue == false,
                        "\(name): «\(key)» tem tradução vazia em \(language)")
                }
            }
        }
    }

    @Test(
        "Só pede tradução o texto que tem palavra fora dos marcadores de valor",
        arguments: [
            ("", false), ("%@", false), ("%lld", false), ("%@:", false), ("%1$@ → %2$@", false), ("%.1f%%", false),
            ("20:00 – 21:00", false), ("${applicationName}", false),
            ("%@ de %@", true), ("Novo Mural", true), ("Abrir mural no ${applicationName}", true), ("%lld cartões", true),
        ])
    func keysWithoutWordsAreSkipped(key: String, expected: Bool) {
        #expect(Self.needsTranslation(key) == expected)
    }

    @Test("Frases de atalho (stringSet), variações de plural e substituições entram na conferência")
    func setsVariationsAndSubstitutionsAreRead() throws {
        let json = #"""
            {"stringSet": {"state": "translated", "values": ["Open"]},
             "variations": {"plural": {"one": {"stringUnit": {"state": "new", "value": ""}}}},
             "substitutions": {"itens": {"variations": {"plural": {"other": {"stringUnit": {"state": "needs_review", "value": "%arg itens"}}}}}}}
            """#
        let localization = try JSONDecoder().decode(Catalog.Localization.self, from: Data(json.utf8))
        #expect(localization.states.sorted() == ["needs_review", "new", "translated"])
        #expect(localization.hasEmptyValue)
    }

    @Test("Tradução em branco é rejeitada mesmo com estado preenchido")
    func blankTranslationValueIsFlagged() throws {
        let blankUnit = #"{"stringUnit": {"state": "needs_review", "value": "   "}}"#
        let emptySet = #"{"stringSet": {"state": "needs_review", "values": []}}"#
        let validUnit = #"{"stringUnit": {"state": "needs_review", "value": "New Board"}}"#
        #expect(try JSONDecoder().decode(Catalog.Localization.self, from: Data(blankUnit.utf8)).hasEmptyValue)
        #expect(try JSONDecoder().decode(Catalog.Localization.self, from: Data(emptySet.utf8)).hasEmptyValue)
        #expect(try JSONDecoder().decode(Catalog.Localization.self, from: Data(validUnit.utf8)).hasEmptyValue == false)
    }

    /// Chave só com marcadores de valor (`%@`, `%lld`, `%1$@`, `${applicationName}`), números e pontuação não tem o que traduzir.
    private static func needsTranslation(_ key: String) -> Bool {
        key.replacing(/%(\d+\$)?[-+ 0#.\d*]*(hh|h|ll|l|q|z|t|j|L)?[@a-zA-Z%]/, with: "")
            .replacing(/\$\{[^}]*\}/, with: "")
            .contains(where: \.isLetter)
    }
}

/// O pedaço do formato `.xcstrings` que a conferência das traduções lê.
private struct Catalog: Decodable {
    struct Entry: Decodable {
        let extractionState: String?
        let shouldTranslate: Bool?
        let localizations: [String: Localization]?
    }

    struct Localization: Decodable {
        struct StringUnit: Decodable {
            let state: String
            let value: String
        }
        struct StringSet: Decodable {
            let state: String
            let values: [String]
        }
        struct Substitution: Decodable {
            let variations: [String: [String: Localization]]?
        }

        let stringUnit: StringUnit?
        /// O conjunto de frases de um atalho (`AppShortcuts.xcstrings`) tem o próprio estado e a lista de frases.
        let stringSet: StringSet?
        /// Variações por plural ou por aparelho: cada uma tem a sua unidade de texto.
        let variations: [String: [String: Localization]]?
        /// Substituições para chaves com vários números/valores: cada variação precisa ser conferida.
        let substitutions: [String: Substitution]?

        var states: [String] {
            [stringUnit?.state, stringSet?.state].compactMap(\.self)
                + (variations ?? [:]).values.flatMap { $0.values.flatMap(\.states) }
                + (substitutions ?? [:]).values.flatMap { ($0.variations ?? [:]).values.flatMap { $0.values.flatMap(\.states) } }
        }

        var hasEmptyValue: Bool {
            if let unit = stringUnit, unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return true
            }
            if let set = stringSet,
                set.values.isEmpty || set.values.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            {
                return true
            }
            if (variations ?? [:]).values.contains(where: { $0.values.contains(where: \.hasEmptyValue) }) {
                return true
            }
            if (substitutions ?? [:]).values.contains(where: {
                ($0.variations ?? [:]).values.contains(where: { $0.values.contains(where: \.hasEmptyValue) })
            }) {
                return true
            }
            return false
        }
    }

    let sourceLanguage: String
    let strings: [String: Entry]
}
