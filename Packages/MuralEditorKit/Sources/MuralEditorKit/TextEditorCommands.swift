import MuralKit
import SwiftUI

/// Os itens do editor de texto no menu Editar: as transformações do texto (com os atalhos ⌘⇧U e ⌘⇧K), o submenu Inserir e, no
/// Mural, "Colar no Mural…" (⌘↩). São os mesmos botões da barra do editor e valem com a janela dele em foco (`textEditorActions`).
/// Os estilos do Markdown (negrito, títulos, listas…) ficam no menu Formatar (`MarkdownFormatMenuContent`).
///
/// O Editor do Buvard põe "Colar no Mural…" no menu Arquivo (`TextEditorPasteMenuItem`) e passa `includesPaste: false`.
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
                // Na barra de menus um submenu fica sempre ligado (o `disabled` só apaga os itens de dentro): sem poder editar (modo
                // Formatado), "Inserir" vira um item desligado, sem submenu, em vez de abrir uma lista toda apagada.
                if actions?.canEdit == true {
                    Menu("Inserir", systemImage: "plus") {
                        ForEach(actions?.insertions ?? TextEditorInsertion.allCases) { insertion in
                            if insertion == .finder { Divider() }
                            Button(insertion.title, systemImage: insertion.symbolName) { actions?.insert(insertion) }
                                .labelStyle(.titleAndIcon)
                        }
                    }
                } else {
                    Button("Inserir", systemImage: "plus") {}
                }
            }
            .disabled(!(actions?.canEdit ?? false))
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

/// O menu Formatar do Editor do Buvard: "Mostrar formatado" (⌃⌘P), os estilos do Markdown e a fonte do editor
/// (`MarkdownFormatMenuContent`), com ⌘= e ⌘− para o tamanho da letra. No Mural, o menu Formatar é do app e vale também para as notas.
public struct TextEditorFormatCommands: Commands {
    @FocusedValue(\.markdownFormatting) private var formatting
    @FocusedValue(\.markdownEditorMode) private var mode

    public init() {}

    public var body: some Commands {
        CommandMenu("Formatar") {
            Toggle(
                "Mostrar formatado",
                isOn: Binding(
                    get: { mode?.wrappedValue == .formatted },
                    set: { mode?.wrappedValue = MarkdownEditorMode(showsFormatted: $0) })
            )
            .keyboardShortcut("p", modifiers: [.control, .command])
            .disabled(mode == nil)
            Divider()
            MarkdownFormatMenuContent(formatting: formatting, includesFontSizeShortcuts: true)
        }
    }
}
