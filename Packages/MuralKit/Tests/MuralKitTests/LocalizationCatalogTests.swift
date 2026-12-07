import Foundation
import Testing

/// Lê os catálogos de textos do repositório (app, Editor, Info.plist, frases dos Atalhos e pacotes) e confere as traduções.
/// Mora no pacote porque o teste do pacote roda fora da App Sandbox: hospedado no app, a leitura do repositório seria barrada.
@Suite("Traduções dos catálogos")
struct LocalizationCatalogTests {
    /// Os quatro idiomas traduzidos; a origem de todos os catálogos é pt-BR.
    private static let translatedLanguages = ["en", "es", "de", "fr"]

    @Test(
        "Todo texto dos catálogos tem tradução nos quatro idiomas e nada está novo ou obsoleto",
        .disabled("liga na L4, quando as traduções existirem"))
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
        // App e Editor (textos e Info.plist), frases dos Atalhos e os pacotes.
        #expect(catalogs.count >= 7, "os catálogos precisam estar no disco: \(catalogs.map(\.lastPathComponent))")

        for url in catalogs {
            let name = url.path.replacingOccurrences(of: root.path + "/", with: "")
            let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
            #expect(catalog.sourceLanguage == "pt-BR", "\(name): a origem tem de ser pt-BR")
            for (key, entry) in catalog.strings where entry.shouldTranslate != false && Self.needsTranslation(key) {
                #expect(entry.extractionState != "stale", "\(name): «\(key)» não existe mais no código")
                for language in Self.translatedLanguages {
                    let states = entry.localizations?[language]?.states ?? []
                    #expect(
                        !states.isEmpty && !states.contains("new") && !states.contains("stale"),
                        "\(name): «\(key)» sem tradução em \(language)")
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
        struct Unit: Decodable { let state: String }
        struct Substitution: Decodable {
            let variations: [String: [String: Localization]]?
        }

        let stringUnit: Unit?
        /// O conjunto de frases de um atalho (`AppShortcuts.xcstrings`) tem o próprio estado.
        let stringSet: Unit?
        /// Variações por plural ou por aparelho: cada uma tem a sua unidade de texto.
        let variations: [String: [String: Localization]]?
        /// Substituições para chaves com vários números/valores: cada variação precisa ser conferida.
        let substitutions: [String: Substitution]?

        var states: [String] {
            [stringUnit, stringSet].compactMap { $0?.state }
                + (variations ?? [:]).values.flatMap { $0.values.flatMap(\.states) }
                + (substitutions ?? [:]).values.flatMap { ($0.variations ?? [:]).values.flatMap { $0.values.flatMap(\.states) } }
        }
    }

    let sourceLanguage: String
    let strings: [String: Entry]
}
