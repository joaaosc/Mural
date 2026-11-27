import SwiftUI
import Testing

@testable import MuralEditorKit

@Suite("Modo do editor de Markdown")
struct MarkdownEditorModeTests {
    @Test("O interruptor \"Mostrar formatado\" liga o modo Formatado e desliga para o Markdown")
    func initFromSwitch() {
        #expect(MarkdownEditorMode(showsFormatted: true) == .formatted)
        #expect(MarkdownEditorMode(showsFormatted: false) == .markdown)
    }

    @Test("⌃⌘P não colide com os atalhos do menu Formatar")
    func shortcutDoesNotCollide() {
        var commands: [MarkdownCommand] = [.table, .divider, MarkdownCommand.linkItem]
        commands += MarkdownInlineStyle.allCases.map { .inline($0) }
        commands += MarkdownParagraphStyle.allCases.map { .paragraph($0) }
        commands += MarkdownListStyle.allCases.map { .list($0) }
        for command in commands {
            guard let shortcut = command.shortcut else { continue }
            #expect(!(shortcut.key == "p" && shortcut.modifiers.contains(.control)), "\(command.title) usa ⌃⌘P")
        }
    }
}
