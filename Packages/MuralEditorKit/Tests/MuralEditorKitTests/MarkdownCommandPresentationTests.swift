import Testing

@testable import MuralEditorKit

@MainActor
@Suite("Atalhos e nomes das formatações")
struct MarkdownCommandPresentationTests {
    @Test("Sem um editor em foco o menu Formatar não reserva tecla nenhuma: o ⌘K fica com o Abrir Rápido do mural")
    func shortcutsOnlyWithAnEditor() {
        #expect(MarkdownFormatMenuContent.shortcut(for: MarkdownCommand.linkItem, hasEditor: false) == nil)
        #expect(MarkdownFormatMenuContent.shortcut(for: .inline(.bold), hasEditor: false) == nil)
        #expect(MarkdownFormatMenuContent.shortcut(for: MarkdownCommand.linkItem, hasEditor: true) != nil)
        #expect(MarkdownFormatMenuContent.shortcut(for: .inline(.bold), hasEditor: true) != nil)
    }

    @Test("Os atalhos do menu Formatar são os de sistema onde há, escritos como no menu, e nunca se repetem")
    func shortcuts() {
        #expect(MarkdownCommand.inline(.bold).shortcutLabel == "⌘B")
        #expect(MarkdownCommand.inline(.strikethrough).shortcutLabel == "⇧⌘X")
        #expect(MarkdownCommand.paragraph(.heading1).shortcutLabel == "⌥⌘1")
        #expect(MarkdownCommand.linkItem.shortcutLabel == "⌘K")
        #expect(MarkdownCommand.table.shortcutLabel == nil)
        #expect(MarkdownCommand.inline(.bold).help == "Negrito (⌘B)")
        #expect(MarkdownCommand.linkItem.help == "Link (⌘K)")
        let commands =
            MarkdownInlineStyle.allCases.map(MarkdownCommand.inline) + MarkdownParagraphStyle.allCases.map(MarkdownCommand.paragraph)
            + MarkdownListStyle.allCases.map(MarkdownCommand.list) + [.divider, .table, .linkItem]
        let labels = commands.compactMap(\.shortcutLabel)
        #expect(Set(labels).count == labels.count)
        #expect(Set(commands.map(\.accessibilityID)).count == commands.count)
        // As transformações do menu Editar não repetem nenhum atalho de Formatar.
        let editLabels = TextEditorWording.formats.compactMap(TextEditorWording.shortcut(for:)).map { "⇧⌘" + $0.uppercased() }
        #expect(Set(editLabels).isDisjoint(with: labels))
    }
}
