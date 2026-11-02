import MuralKit
import SwiftUI

/// Os itens do editor de texto no menu Editar: as formatações (com os atalhos ⌘⇧L, ⌘⇧T, ⌘⇧U e ⌘⇧K), o submenu Inserir e, no Mural,
/// "Colar no Mural…" (⌘↩). São os mesmos botões da barra do editor e valem com a janela dele em foco (`textEditorActions`).
///
/// O Editor do Mural põe "Colar no Mural…" no menu Arquivo (`TextEditorPasteMenuItem`) e passa `includesPaste: false`.
public struct TextEditorMenuCommands: Commands {
    let includesPaste: Bool

    @FocusedValue(\.textEditorActions) private var actions

    public init(includesPaste: Bool = true) {
        self.includesPaste = includesPaste
    }

    public var body: some Commands {
        CommandGroup(after: .textEditing) {
            Section {
                ForEach(TextEditorWording.formats) { format in
                    Button(format.title, systemImage: format.symbolName) { actions?.applyFormat(format) }
                        .keyboardShortcut(
                            TextEditorWording.shortcut(for: format).map { KeyEquivalent($0) }.map {
                                KeyboardShortcut($0, modifiers: [.command, .shift])
                            })
                }
                Menu("Inserir", systemImage: "plus") {
                    ForEach(actions?.insertions ?? TextEditorInsertion.allCases) { insertion in
                        if insertion == .finder { Divider() }
                        Button(insertion.title, systemImage: insertion.symbolName) { actions?.insert(insertion) }
                            .labelStyle(.titleAndIcon)
                    }
                }
            }
            .disabled(actions == nil)
            if includesPaste {
                TextEditorPasteMenuItem()
            }
        }
    }
}

/// "Colar no Mural…" (⌘↩), ligado só com texto no editor em foco e alguém para receber o pedido.
public struct TextEditorPasteMenuItem: View {
    @FocusedValue(\.textEditorActions) private var actions

    public init() {}

    public var body: some View {
        Button("Colar no Mural…", systemImage: "arrow.down.doc") { actions?.requestPaste() }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!(actions?.canPaste ?? false))
    }
}

/// O menu Formatar do Editor do Mural: negrito (⌘B) e itálico (⌘I) no texto do editor. No Mural, o menu Formatar é do app e vale
/// também para as notas.
public struct TextEditorFormatCommands: Commands {
    @FocusedValue(\.textEditorActions) private var actions

    public init() {}

    public var body: some Commands {
        CommandMenu("Formatar") {
            Section {
                Button("Negrito", systemImage: "bold") { actions?.applyEmphasis(.bold) }
                    .keyboardShortcut("b", modifiers: .command)
                Button("Itálico", systemImage: "italic") { actions?.applyEmphasis(.italic) }
                    .keyboardShortcut("i", modifiers: .command)
            }
            .disabled(actions == nil)
        }
    }
}
