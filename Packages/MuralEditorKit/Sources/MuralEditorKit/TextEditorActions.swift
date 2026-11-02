import MuralKit
import SwiftUI

/// O que o menu Editar e o menu Formatar fazem no editor de texto, publicado enquanto a janela dele é a do foco.
public struct TextEditorActions {
    public let applyFormat: (PasteTextFormat) -> Void
    public let applyEmphasis: (MarkdownEmphasis) -> Void
    public let insert: (TextEditorInsertion) -> Void
    public let requestPaste: () -> Void
    /// Há texto para colar no mural.
    public let canPaste: Bool
    /// Os itens de Inserir que o app oferece (`TextEditorInsertion.available(in:)`), na ordem do menu.
    public let insertions: [TextEditorInsertion]
}

extension FocusedValues {
    /// Presente só enquanto a janela do editor de texto tem o foco.
    @Entry public var textEditorActions: TextEditorActions?
}
