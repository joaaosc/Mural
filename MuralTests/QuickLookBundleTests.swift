import Foundation
import Testing

/// A miniatura e a prévia do Finder vão dentro do pacote do Buvard, em `Contents/PlugIns`. O host destes testes é o Buvard construído.
@Suite("Quick Look no pacote")
struct QuickLookBundleTests {
    @Test(
        "O pacote traz a miniatura e a prévia do Finder, para os mesmos tipos de arquivo que o app abre",
        arguments: [
            ("MuralThumbnail", "com.joaocosta.Mural.Thumbnail", "com.apple.quicklook.thumbnail"),
            ("MuralPreview", "com.joaocosta.Mural.Preview", "com.apple.quicklook.preview"),
        ])
    func extensionIsEmbedded(name: String, identifier: String, point: String) throws {
        let plugIns = try #require(Bundle.main.builtInPlugInsURL)
        let plugIn = try #require(Bundle(url: plugIns.appending(path: "\(name).appex", directoryHint: .isDirectory)))
        #expect(plugIn.bundleIdentifier == identifier)

        // Um destes valores errado e o sistema ignora a extensão sem avisar.
        let info = try #require(plugIn.object(forInfoDictionaryKey: "NSExtension") as? [String: Any])
        #expect(info["NSExtensionPointIdentifier"] as? String == point)
        #expect((info["NSExtensionPrincipalClass"] as? String)?.hasPrefix("\(name).") == true)
        let attributes = try #require(info["NSExtensionAttributes"] as? [String: Any])
        let types = try #require(attributes["QLSupportedContentTypes"] as? [String])
        let documents = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]])
        #expect(Set(types) == Set(documents.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }))

        // Os nomes que o desenho escreve (Mapas, Tempo, as datas) seguem o idioma do app.
        #expect(Set(plugIn.localizations).isSuperset(of: ["pt-BR", "en", "es", "de", "fr"]))
    }
}
