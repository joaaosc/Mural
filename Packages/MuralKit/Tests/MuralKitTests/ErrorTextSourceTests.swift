import Foundation
import Testing

/// Lê os fontes das mensagens de erro e vigia o contraste: texto pequeno em vermelho fica perto de 3,6:1 no claro. O vermelho
/// fica só no ícone (`ErrorMessageLabel`) e o texto na cor primária.
@Suite("Mensagens de erro: vermelho só no ícone")
struct ErrorTextSourceTests {
    private static let files = [
        "Mural/Books/BookSearchSheet.swift",
        "Mural/Integrations/VoiceMemoSheet.swift",
        "Mural/Integrations/Shortcuts/ShortcutPickerSheet.swift",
        "Mural/Diagrams/DiagramEditorSheet.swift",
        "Mural/Tabs/SidebarOrganizationNotice.swift",
        "Mural/Integrations/PlaceSearchSheet.swift",
        "Mural/Chrome/NameSheet.swift",
    ]

    private func source(_ path: String) throws -> String {
        // Este arquivo fica em <raiz>/Packages/MuralKit/Tests/MuralKitTests: cinco componentes acima está a raiz do repositório.
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test("As folhas e avisos usam ErrorMessageLabel e nenhum texto em .red")
    func errorsUseTheSharedLabel() throws {
        for path in Self.files {
            let text = try source(path)
            #expect(text.contains("ErrorMessageLabel("), "\(path) mostra o erro pelo ErrorMessageLabel")
            #expect(!text.contains("foregroundStyle(.red)"), "\(path) não pinta texto de vermelho")
        }
    }

    @Test("O ErrorMessageLabel põe o texto em .primary e o vermelho só no ícone")
    func labelKeepsTextPrimary() throws {
        let text = try source("Mural/Chrome/ErrorMessageLabel.swift")
        #expect(text.contains("Text(message).foregroundStyle(.primary)"))
        #expect(text.components(separatedBy: "foregroundStyle(.red)").count == 2, "o vermelho aparece uma vez, no ícone")
    }
}
