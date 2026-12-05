import Foundation
import Testing

/// Vigia a infraestrutura dos idiomas. Os textos nascem em português (origem pt-BR dos catálogos), mas a região de
/// desenvolvimento do app é o inglês: é ela que o sistema usa para quem tem um idioma sem tradução (italiano, japonês).
/// Por isso o app pronto precisa levar a pasta `pt-BR.lproj` com o texto de origem; sem ela, quem usa português veria inglês.
@Suite("Infraestrutura dos idiomas")
struct LocalizationSetupTests {
    /// Os cinco idiomas do app; o primeiro é a origem dos textos.
    private static let languages = ["pt-BR", "en", "es", "de", "fr"]

    @Test("O recuo de quem usa um idioma sem tradução é o inglês")
    func developmentLocalizationIsEnglish() {
        #expect(Bundle.main.developmentLocalization == "en")
    }

    // A pasta de um idioma só entra no app quando o catálogo tem texto nele: até a L4, o app leva só pt-BR e en.
    @Test("O app pronto leva os cinco idiomas", .disabled("liga na L4, quando as traduções existirem"))
    func appShipsTheFiveLanguages() {
        let shipped = Set(Bundle.main.localizations)
        for language in Self.languages {
            #expect(shipped.contains(language), "falta \(language) no app: \(shipped.sorted())")
        }
    }

    @Test("A pasta pt-BR.lproj tem a tabela Localizable com o texto de origem")
    func portugueseTableCarriesTheSourceText() throws {
        let url = try #require(
            Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "pt-BR"),
            "sem pt-BR.lproj/Localizable.strings, quem usa português cairia no inglês")
        let table = try #require(NSDictionary(contentsOf: url) as? [String: String])
        #expect(table["Novo Mural"] == "Novo Mural")
    }

    @Test("Quem usa português fica no português e um idioma sem tradução cai no inglês", arguments: [(["pt-BR"], "pt-BR"), (["it"], "en")])
    func preferenceResolvesToTheRightLanguage(preferences: [String], expected: String) {
        let chosen = Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: preferences)
        #expect(chosen.first == expected, "\(preferences) → \(chosen)")
    }

    @Test(
        "Uma variante regional cai no idioma traduzido",
        .disabled("liga na L4, quando as traduções existirem"),
        arguments: [(["es-MX"], "es"), (["de-AT"], "de"), (["fr-CA"], "fr")])
    func regionalVariantResolvesToTheTranslation(preferences: [String], expected: String) {
        preferenceResolvesToTheRightLanguage(preferences: preferences, expected: expected)
    }

    @Test(
        "Todo texto dos catálogos tem tradução nos quatro idiomas e nada está novo ou obsoleto",
        .disabled("liga na L4, quando as traduções existirem"))
    func catalogsAreFullyTranslated() throws {
        // Este arquivo fica em <raiz>/MuralTests: um componente acima está a raiz do repositório.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        var catalogs: [URL] = []
        for folder in ["Mural", "Editor", "Packages"] {
            // Pastas ocultas ficam de fora: é onde mora o `.build` dos pacotes.
            let files = FileManager.default.enumerator(
                at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            catalogs += (files?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "xcstrings" }
        }
        // App e Editor (textos e Info.plist), frases dos Atalhos e os dois pacotes.
        #expect(catalogs.count >= 7, "os catálogos precisam estar no disco: \(catalogs.map(\.lastPathComponent))")

        for url in catalogs {
            let name = url.path.replacingOccurrences(of: root.path + "/", with: "")
            let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
            #expect(catalog.sourceLanguage == "pt-BR", "\(name): a origem tem de ser pt-BR")
            for (key, entry) in catalog.strings where entry.shouldTranslate != false {
                #expect(entry.extractionState != "stale", "\(name): «\(key)» não existe mais no código")
                for language in Self.languages.dropFirst() {
                    let states = entry.localizations?[language]?.states ?? []
                    #expect(
                        !states.isEmpty && !states.contains("new") && !states.contains("stale"),
                        "\(name): «\(key)» sem tradução em \(language)")
                }
            }
        }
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
        let stringUnit: Unit?
        /// Variações por plural ou por aparelho: cada uma tem a sua unidade de texto.
        let variations: [String: [String: Localization]]?

        var states: [String] {
            (stringUnit.map { [$0.state] } ?? []) + (variations ?? [:]).values.flatMap { $0.values.flatMap(\.states) }
        }
    }

    let sourceLanguage: String
    let strings: [String: Entry]
}
