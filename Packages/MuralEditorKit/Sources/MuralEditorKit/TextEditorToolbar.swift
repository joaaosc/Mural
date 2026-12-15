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
            Picker(
                String(localized: "Estilo", bundle: #bundle, comment: "Lista de escolha do estilo do parágrafo na barra do editor."),
                selection: paragraph
            ) {
                ForEach(MarkdownParagraphStyle.allCases) { style in
                    Text(MarkdownCommand.paragraph(style).title).tag(style)
                }
            }
            .pickerStyle(.menu)
            // Largura fixa: o nome muda com a linha do cursor, e a barra não pode pular a cada linha.
            .frame(width: 132)
            .help(
                String(
                    localized: "Estilo do parágrafo: corpo, títulos (⌥⌘1 a ⌥⌘3), citação (⌘') ou bloco de código (⌥⌘C)", bundle: #bundle,
                    comment: "Dica da lista de estilos do parágrafo. Os símbolos entre parênteses são atalhos do teclado: mantenha-os.")
            )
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
            Menu(
                String(localized: "Fonte", bundle: #bundle, comment: "Menu com a letra e o tamanho do texto do editor."),
                systemImage: "textformat"
            ) {
                EditorFontPickers(design: $fontDesign, size: $fontSize)
            }
            .help(
                String(
                    localized: "Letra e tamanho do texto do editor", bundle: #bundle,
                    comment: "Dica do menu Fonte na barra do editor.")
            )
            .accessibilityIdentifier("editor-toolbar-font")
            insertMenu
        }
        // As transformações também estão no menu Editar: são as primeiras a ir para o "»" numa janela estreita.
        // No menu de transbordo ("»"), um `Menu` com `.disabled(true)` continua abrindo o submenu; sem edição, vira um botão desabilitado.
        ToolbarItem(placement: .principal) {
            if actions.canEdit {
                Menu(
                    String(
                        localized: "Transformar texto", bundle: #bundle,
                        comment: "Menu da barra do editor com as transformações do texto (arrumar espaços, maiúsculas, minúsculas)."),
                    systemImage: "ellipsis.circle"
                ) {
                    ForEach(TextEditorWording.formats) { format in
                        Button(format.title, systemImage: format.symbolName) { actions.applyFormat(format) }
                            .accessibilityIdentifier("text-editor-format-\(format.rawValue)")
                    }
                }
                .help(
                    String(
                        localized: "Arrumar espaços, juntar linhas, maiúsculas e minúsculas", bundle: #bundle,
                        comment: "Dica do menu Transformar texto: lista o que ele faz.")
                )
                .accessibilityIdentifier("text-editor-more-formats")
            } else {
                Button(
                    String(
                        localized: "Transformar texto", bundle: #bundle,
                        comment: "Menu da barra do editor com as transformações do texto (arrumar espaços, maiúsculas, minúsculas)."),
                    systemImage: "ellipsis.circle"
                ) {}
                .disabled(true)
                .help(
                    String(
                        localized: "Arrumar espaços, juntar linhas, maiúsculas e minúsculas", bundle: #bundle,
                        comment: "Dica do menu Transformar texto: lista o que ele faz.")
                )
                .accessibilityIdentifier("text-editor-more-formats")
            }
        }
        .visibilityPriority(.low)
        ToolbarItem(placement: .primaryAction) {
            Button(
                String(localized: "Exportar como Markdown…", bundle: #bundle),
                systemImage: "square.and.arrow.up", action: actions.exportMarkdown
            )
            .help(String(localized: "Exportar como Markdown…", bundle: #bundle))
            .disabled(!actions.canPaste)
            .accessibilityIdentifier("editor-export-markdown")
        }
        .visibilityPriority(.high)
        ToolbarItem(placement: .primaryAction) {
            Button(
                String(
                    localized: "Colar no Mural…", bundle: #bundle,
                    comment:
                        "Botão que leva o texto do editor para um mural (o quadro do app Buvard). As reticências indicam que pede a escolha do mural."
                ),
                systemImage: "arrow.down.doc", action: actions.requestPaste
            )
            .labelStyle(.titleAndIcon)
            .buttonStyle(.borderedProminent)
            .disabled(!actions.canPaste)
            .help(
                String(
                    localized: "Colar o texto num mural (⌘↩)", bundle: #bundle,
                    comment: "Dica do botão Colar no Mural. 'Mural' é o quadro do app; o símbolo entre parênteses é o atalho: mantenha-o.")
            )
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

    @ViewBuilder
    private var insertMenu: some View {
        if actions.canEdit {
            Menu(
                String(
                    localized: "Inserir", bundle: #bundle,
                    comment: "Menu da barra do editor que insere tabela, fotos, músicas e outros itens no texto."),
                systemImage: "plus"
            ) {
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
            .help(
                String(
                    localized: "Inserir tabela, linha divisória, fotos, músicas, lembretes, links e contatos", bundle: #bundle,
                    comment: "Dica do menu Inserir da barra do editor: lista o que ele insere.")
            )
            .accessibilityIdentifier("text-editor-insert")
        } else {
            Button(
                String(
                    localized: "Inserir", bundle: #bundle,
                    comment: "Menu da barra do editor que insere tabela, fotos, músicas e outros itens no texto."),
                systemImage: "plus"
            ) {}
            .disabled(true)
            .help(
                String(
                    localized: "Inserir tabela, linha divisória, fotos, músicas, lembretes, links e contatos", bundle: #bundle,
                    comment: "Dica do menu Inserir da barra do editor: lista o que ele insere.")
            )
            .accessibilityIdentifier("text-editor-insert")
        }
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
