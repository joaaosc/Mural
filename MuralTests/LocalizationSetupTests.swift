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

    // Quem usa o Mac em inglês, mesmo com a região Brasil (`en-BR`), vê o app em inglês: os textos do sistema já saem em inglês
    // e os do app também, a partir da L4. Para ter o Buvard em português: Ajustes do Sistema › Geral › Idioma e Região ›
    // Aplicativos. Os testes de interface forçam o português (`launchInPortuguese`).
    @Test(
        "Quem usa português fica no português; inglês e idioma sem tradução caem no inglês",
        arguments: [(["pt-BR"], "pt-BR"), (["it"], "en"), (["en-BR"], "en")])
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
}
