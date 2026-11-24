import Foundation
import Testing

/// O Editor do Buvard vai dentro do pacote do Buvard, em `Contents/Helpers`, como app próprio. O host destes testes é o Buvard
/// construído, então `Bundle.main` é o mesmo pacote que vai para o usuário.
@Suite("Editor auxiliar no pacote")
struct EditorHelperBundleTests {
    @Test("O pacote do Buvard traz o Editor do Buvard em Contents/Helpers, com identificador e ícone próprios")
    func helperIsEmbeddedInTheMuralBundle() throws {
        #expect(Bundle.main.bundleIdentifier == "com.joaocosta.Mural")
        let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/Editor do Buvard.app", directoryHint: .isDirectory)
        #expect(FileManager.default.fileExists(atPath: url.path), "o auxiliar deveria estar em \(url.path)")
        let helper = try #require(Bundle(url: url))

        #expect(helper.bundleIdentifier == "com.joaocosta.Mural.Editor")
        #expect(helper.object(forInfoDictionaryKey: "CFBundleName") as? String == "Editor do Buvard")
        #expect(helper.object(forInfoDictionaryKey: "CFBundleIconName") as? String == "EditorIcon")
        // Aparece no Dock e no ⌘-Tab: `LSUIElement` desligado.
        #expect(helper.object(forInfoDictionaryKey: "LSUIElement") as? Bool != true)
        let executable = try #require(helper.executableURL)
        #expect(FileManager.default.isExecutableFile(atPath: executable.path))
    }
}
