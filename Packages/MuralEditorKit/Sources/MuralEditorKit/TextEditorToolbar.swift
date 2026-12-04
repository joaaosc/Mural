import MuralKit
import SwiftUI

/// A barra de ferramentas do editor de texto, em grupos como a do Notas e a do Pages: o estilo do parágrafo; as ênfases (negrito,
/// itálico, tachado, código e marca-texto); as listas; citação, bloco de código e link; a fonte, o Inserir e as transformações do
/// texto; à direita "Colar no Mural…".
///
/// Os botões de estilo são de ligar e desligar: ficam acesos quando a seleção está no estilo (`MarkdownFormattingState`) e, ao
/// clicar, alternam. O vidro dos itens é o da barra do sistema: nada aqui leva `glassEffect`. Com a janela estreita, o sistema
/// manda os grupos de menor prioridade ao menu "»". Tudo também está no menu Formatar (`MarkdownFormatMenuContent`), com os atalhos.
struct TextEditorToolbar: ToolbarContent {
    let actions: TextEditorActions
    let formatting: MarkdownFormattingAction
    let state: MarkdownFormattingState
    @Binding var fontDesign: EditorFontDesign
    @Binding var fontSize: EditorFontSize

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Picker("Estilo", selection: paragraph) {
                ForEach(MarkdownParagraphStyle.allCases) { style in
                    Text(MarkdownCommand.paragraph(style).title).tag(style)
                }
            }
            .pickerStyle(.menu)
            // Largura fixa: o nome muda com a linha do cursor, e a barra não pode pular a cada linha.
            .frame(width: 132)
            .help("Estilo do parágrafo: corpo, títulos (⌥⌘1 a ⌥⌘3), citação (⌘') ou bloco de código (⌥⌘C)")
            .disabled(!actions.canEdit)
            .accessibilityIdentifier("editor-toolbar-paragraph")
        }
        .visibilityPriority(.high)
        ToolbarItemGroup(placement: .principal) {
            ForEach(MarkdownInlineStyle.allCases) { style in
                toggle(.inline(style), isOn: state.inline.contains(style))
            }
        }
        .visibilityPriority(.high)
        // Grupos separados: cada um ganha o próprio vidro na barra.
        ToolbarSpacer(.fixed, placement: .principal)
        ToolbarItemGroup(placement: .principal) {
            ForEach(MarkdownListStyle.allCases) { style in
                toggle(.list(style), isOn: state.list == style)
            }
        }
        .visibilityPriority(.low)
        ToolbarSpacer(.fixed, placement: .principal)
        ToolbarItemGroup(placement: .principal) {
            toggle(.paragraph(.quote), isOn: state.paragraph == .quote)
            toggle(.paragraph(.code), isOn: state.paragraph == .code)
            Button(MarkdownCommand.linkItem.title, systemImage: MarkdownCommand.linkItem.symbolName, action: formatting.requestLink)
                .help(MarkdownCommand.linkItem.help)
                .accessibilityIdentifier(MarkdownCommand.linkItem.accessibilityID)
                .disabled(!actions.canEdit)
        }
        ToolbarSpacer(.fixed, placement: .principal)
        ToolbarItemGroup(placement: .principal) {
            Menu("Fonte", systemImage: "textformat") {
                EditorFontPickers(design: $fontDesign, size: $fontSize)
            }
            .help("Letra e tamanho do texto do editor")
            .accessibilityIdentifier("editor-toolbar-font")
            insertMenu
        }
        // As transformações também estão no menu Editar: são as primeiras a ir para o "»" numa janela estreita.
        ToolbarItem(placement: .principal) {
            Menu("Transformar texto", systemImage: "ellipsis.circle") {
                ForEach(TextEditorWording.formats) { format in
                    Button(format.title, systemImage: format.symbolName) { actions.applyFormat(format) }
                        .accessibilityIdentifier("text-editor-format-\(format.rawValue)")
                }
            }
            .disabled(!actions.canEdit)
            .help("Arrumar espaços, juntar linhas, maiúsculas e minúsculas")
            .accessibilityIdentifier("text-editor-more-formats")
        }
        .visibilityPriority(.low)
        ToolbarItem(placement: .primaryAction) {
            Button("Colar no Mural…", systemImage: "arrow.down.doc", action: actions.requestPaste)
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderedProminent)
                .disabled(!actions.canPaste)
                .help("Colar o texto num mural (⌘↩)")
                .accessibilityIdentifier("text-editor-paste")
        }
        .visibilityPriority(.high)
    }

    /// O estilo do parágrafo da seleção; escolher o mesmo não faz nada (no menu Formatar, escolher de novo volta ao corpo).
    private var paragraph: Binding<MarkdownParagraphStyle> {
        Binding(
            get: { state.paragraph },
            set: { style in if style != state.paragraph { formatting.perform(.paragraph(style)) } })
    }

    private var insertMenu: some View {
        Menu("Inserir", systemImage: "plus") {
            ForEach([MarkdownCommand.table, .divider], id: \.self) { command in
                Button(command.title, systemImage: command.symbolName) { formatting.perform(command) }
                    .labelStyle(.titleAndIcon)
                    .accessibilityIdentifier(command.accessibilityID)
            }
            Divider()
            ForEach(actions.insertions) { insertion in
                if insertion == .finder { Divider() }
                Button(insertion.title, systemImage: insertion.symbolName) { actions.insert(insertion) }
                    .labelStyle(.titleAndIcon)
                    .accessibilityIdentifier("text-editor-insert-\(insertion.rawValue)")
            }
        }
        .disabled(!actions.canEdit)
        .help("Inserir tabela, linha divisória, fotos, músicas, lembretes, links e contatos")
        .accessibilityIdentifier("text-editor-insert")
    }

    /// Um botão de estilo, aceso quando a seleção está nele.
    private func toggle(_ command: MarkdownCommand, isOn: Bool) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in formatting.perform(command) })) {
            Label(command.title, systemImage: command.symbolName)
        }
        .toggleStyle(.button)
        .disabled(!actions.canEdit)
        .help(command.help)
        .accessibilityIdentifier(command.accessibilityID)
    }
}
