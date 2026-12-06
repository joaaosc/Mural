import SwiftUI

/// Como cada ação aparece na barra e no menu Formatar: o nome, o símbolo, o atalho e o identificador estável dos testes.
extension MarkdownCommand {
    /// "Link…" sem endereço, só para mostrar o item; o endereço vem da folha do link.
    public static let linkItem = MarkdownCommand.link(URL(filePath: "/"))

    public var title: String {
        switch self {
        case .inline(.bold):
            String(localized: "Negrito", bundle: #bundle, comment: "Formatação do texto: negrito.")
        case .inline(.italic):
            String(localized: "Itálico", bundle: #bundle, comment: "Formatação do texto: itálico.")
        case .inline(.strikethrough):
            String(localized: "Tachado", bundle: #bundle, comment: "Formatação do texto: tachado, com um risco no meio.")
        case .inline(.code):
            String(localized: "Código", bundle: #bundle, comment: "Formatação do texto: trecho de código dentro da linha.")
        case .inline(.highlight):
            String(localized: "Marca-texto", bundle: #bundle, comment: "Formatação do texto: marca-texto, fundo colorido.")
        case .paragraph(.body):
            String(localized: "Corpo", bundle: #bundle, comment: "Estilo de parágrafo: texto comum, sem título.")
        case .paragraph(.heading1):
            String(localized: "Título 1", bundle: #bundle, comment: "Estilo de parágrafo: título de nível 1, o maior.")
        case .paragraph(.heading2):
            String(localized: "Título 2", bundle: #bundle, comment: "Estilo de parágrafo: título de nível 2.")
        case .paragraph(.heading3):
            String(localized: "Título 3", bundle: #bundle, comment: "Estilo de parágrafo: título de nível 3.")
        case .paragraph(.quote):
            String(localized: "Citação", bundle: #bundle, comment: "Estilo de parágrafo: citação.")
        case .paragraph(.code):
            String(localized: "Bloco de código", bundle: #bundle, comment: "Estilo de parágrafo: bloco de código com várias linhas.")
        case .list(.bullet):
            String(localized: "Lista com marcadores", bundle: #bundle, comment: "Estilo de lista: com marcadores (bolinhas).")
        case .list(.numbered):
            String(localized: "Lista numerada", bundle: #bundle, comment: "Estilo de lista: numerada.")
        case .list(.task):
            String(localized: "Lista de tarefas", bundle: #bundle, comment: "Estilo de lista: tarefas com caixa de marcar.")
        case .divider:
            String(localized: "Linha divisória", bundle: #bundle, comment: "Item que insere uma linha horizontal separando o texto.")
        case .table:
            String(localized: "Tabela", bundle: #bundle, comment: "Item que insere uma tabela no texto.")
        case .link:
            String(
                localized: "Link…", bundle: #bundle,
                comment: "Item que transforma o texto em link da web ou insere um link; as reticências indicam que pede o endereço.")
        }
    }

    public var symbolName: String {
        switch self {
        case .inline(.bold): "bold"
        case .inline(.italic): "italic"
        case .inline(.strikethrough): "strikethrough"
        case .inline(.code): "chevron.left.forwardslash.chevron.right"
        case .inline(.highlight): "highlighter"
        case .paragraph(.body): "text.alignleft"
        case .paragraph(.heading1), .paragraph(.heading2), .paragraph(.heading3): "textformat.size"
        case .paragraph(.quote): "text.quote"
        case .paragraph(.code): "curlybraces"
        case .list(.bullet): "list.bullet"
        case .list(.numbered): "list.number"
        case .list(.task): "checklist"
        case .divider: "minus"
        case .table: "tablecells"
        case .link: "link"
        }
    }

    /// A tecla do atalho no menu Formatar e os modificadores além do ⌘. Os de sistema onde há (⌘B, ⌘I, ⌘K); os outros sem colidir
    /// com nada do Buvard nem do Editor do Buvard (⇧⌘L e ⇧⌘T eram das listas no menu Editar e continuam delas).
    var shortcut: (key: Character, modifiers: EventModifiers)? {
        switch self {
        case .inline(.bold): ("b", [])
        case .inline(.italic): ("i", [])
        case .inline(.strikethrough): ("x", .shift)
        case .inline(.code): ("c", .shift)
        case .inline(.highlight): ("h", .shift)
        case .paragraph(.body): ("0", .option)
        case .paragraph(.heading1): ("1", .option)
        case .paragraph(.heading2): ("2", .option)
        case .paragraph(.heading3): ("3", .option)
        case .paragraph(.quote): ("'", [])
        case .paragraph(.code): ("c", .option)
        case .list(.bullet): ("l", .shift)
        case .list(.numbered): ("l", .option)
        case .list(.task): ("t", .shift)
        case .link: ("k", [])
        case .divider, .table: nil
        }
    }

    public var keyboardShortcut: KeyboardShortcut? {
        shortcut.map { KeyboardShortcut(KeyEquivalent($0.key), modifiers: $0.modifiers.union(.command)) }
    }

    /// O atalho como o menu o escreve ("⇧⌘X"), para a dica dos botões.
    public var shortcutLabel: String? {
        guard let shortcut else { return nil }
        var label = ""
        if shortcut.modifiers.contains(.control) { label += "⌃" }
        if shortcut.modifiers.contains(.option) { label += "⌥" }
        if shortcut.modifiers.contains(.shift) { label += "⇧" }
        return label + "⌘" + shortcut.key.uppercased()
    }

    /// A dica do botão: o nome e o atalho, "Negrito (⌘B)".
    public var help: String {
        let name = title.hasSuffix("…") ? String(title.dropLast()) : title
        return shortcutLabel.map {
            String(
                localized: "\(name) (\($0))", bundle: #bundle,
                comment: "Dica de um botão do editor: o nome da ação e, entre parênteses, o atalho do teclado. Ex.: Negrito (⌘B).")
        } ?? name
    }

    /// O identificador do botão na barra: `editor-toolbar-bold`, `editor-toolbar-codeblock`…
    public var accessibilityID: String {
        let name =
            switch self {
            case .inline(let style): style.rawValue
            case .paragraph(.code): "codeblock"
            case .paragraph(let style): style.rawValue
            case .list(let style): style.rawValue
            case .divider: "divider"
            case .table: "table"
            case .link: "link"
            }
        return "editor-toolbar-\(name)"
    }
}

/// A formatação do editor de Markdown que tem o foco, para o menu Formatar: o editor de texto ou a nota editada dentro do mural.
public struct MarkdownFormattingAction {
    public let perform: (MarkdownCommand) -> Void
    /// Abre a folha que pede o endereço do link.
    public let requestLink: () -> Void

    public init(perform: @escaping (MarkdownCommand) -> Void, requestLink: @escaping () -> Void) {
        self.perform = perform
        self.requestLink = requestLink
    }
}

extension FocusedValues {
    /// Presente só enquanto um editor de Markdown (o editor de texto ou a nota em edição) tem o foco.
    @Entry public var markdownFormatting: MarkdownFormattingAction?
}

/// O conteúdo do menu Formatar: estilos de parágrafo, ênfases, listas, o que se insere no texto e a fonte do editor, com os atalhos.
/// O mesmo no Mural (para o editor de texto e para as notas) e no Editor do Buvard; desligado sem um editor com o foco.
public struct MarkdownFormatMenuContent: View {
    let formatting: MarkdownFormattingAction?
    /// ⌘= e ⌘− mudam o tamanho da letra. Só no Editor do Buvard: no Mural eles ampliam o mural e a página do cartão.
    let includesFontSizeShortcuts: Bool

    @AppStorage(EditorFontDesign.storageKey, store: EditorFontPreferences.store) private var fontDesign = EditorFontDesign.system
    @AppStorage(EditorFontSize.storageKey, store: EditorFontPreferences.store) private var fontSize = EditorFontSize.regular

    public init(formatting: MarkdownFormattingAction?, includesFontSizeShortcuts: Bool = false) {
        self.formatting = formatting
        self.includesFontSizeShortcuts = includesFontSizeShortcuts
    }

    public var body: some View {
        Section {
            ForEach(MarkdownParagraphStyle.allCases) { item(.paragraph($0)) }
        }
        .disabled(formatting == nil)
        Section {
            ForEach(MarkdownInlineStyle.allCases) { item(.inline($0)) }
        }
        .disabled(formatting == nil)
        Section {
            ForEach(MarkdownListStyle.allCases) { item(.list($0)) }
        }
        .disabled(formatting == nil)
        Section {
            Button(MarkdownCommand.linkItem.title, systemImage: MarkdownCommand.linkItem.symbolName) { formatting?.requestLink() }
                .keyboardShortcut(activeShortcut(for: MarkdownCommand.linkItem))
            item(.table)
            item(.divider)
        }
        .disabled(formatting == nil)
        Menu(
            String(localized: "Fonte", bundle: #bundle, comment: "Menu com a letra e o tamanho do texto do editor."),
            systemImage: "textformat"
        ) {
            EditorFontPickers(design: $fontDesign, size: $fontSize)
            Divider()
            Button(
                String(localized: "Aumentar Letra", bundle: #bundle, comment: "Item do menu Fonte: aumenta o tamanho da letra do editor.")
            ) { if let larger = fontSize.larger { fontSize = larger } }
            .keyboardShortcut(includesFontSizeShortcuts ? KeyboardShortcut("=", modifiers: .command) : nil)
            .disabled(fontSize.larger == nil)
            Button(
                String(localized: "Diminuir Letra", bundle: #bundle, comment: "Item do menu Fonte: diminui o tamanho da letra do editor.")
            ) { if let smaller = fontSize.smaller { fontSize = smaller } }
            .keyboardShortcut(includesFontSizeShortcuts ? KeyboardShortcut("-", modifiers: .command) : nil)
            .disabled(fontSize.smaller == nil)
        }
        .disabled(formatting == nil)
    }

    private func item(_ command: MarkdownCommand) -> some View {
        Button(command.title, systemImage: command.symbolName) { formatting?.perform(command) }
            .keyboardShortcut(activeShortcut(for: command))
    }

    /// O atalho só vale com um editor em foco. Um item desligado que ainda declara o atalho engole a tecla de outro menu que
    /// venha depois dele (o ⌘K do Link tirava o ⌘K do Abrir Rápido no mural).
    private func activeShortcut(for command: MarkdownCommand) -> KeyboardShortcut? {
        Self.shortcut(for: command, hasEditor: formatting != nil)
    }

    static func shortcut(for command: MarkdownCommand, hasEditor: Bool) -> KeyboardShortcut? {
        hasEditor ? command.keyboardShortcut : nil
    }
}

/// O desenho e o tamanho da letra do editor, como duas listas de escolha (no menu "Aa" da barra e no menu Formatar).
struct EditorFontPickers: View {
    @Binding var design: EditorFontDesign
    @Binding var size: EditorFontSize

    var body: some View {
        Picker(
            String(localized: "Letra", bundle: #bundle, comment: "Lista de escolha do desenho da letra do editor (Sistema, Serifa, Mono)."),
            selection: $design
        ) {
            ForEach(EditorFontDesign.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.inline)
        Picker(
            String(localized: "Tamanho", bundle: #bundle, comment: "Lista de escolha do tamanho da letra do editor."),
            selection: $size
        ) {
            ForEach(EditorFontSize.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.inline)
    }
}
