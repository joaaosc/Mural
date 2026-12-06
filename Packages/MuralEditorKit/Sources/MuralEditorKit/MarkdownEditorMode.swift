import SwiftUI

/// Como o texto Markdown aparece num editor: como é escrito ou formatado (títulos, listas, negrito…). O campo de texto continua
/// montado por baixo da prévia formatada, para o desfazer e a seleção sobreviverem à troca.
public nonisolated enum MarkdownEditorMode: String, CaseIterable, Identifiable, Sendable {
    case markdown
    case formatted

    public var id: String { rawValue }

    /// O modo de um interruptor "Mostrar formatado".
    public init(showsFormatted: Bool) { self = showsFormatted ? .formatted : .markdown }

    public var title: String {
        switch self {
        case .markdown:
            String(
                localized: "Markdown", bundle: #bundle,
                comment:
                    "Modo do editor de texto em que o texto aparece como é escrito, com os símbolos do Markdown. Nome da linguagem: não traduzir."
            )
        case .formatted:
            String(
                localized: "Formatado", bundle: #bundle,
                comment: "Modo do editor de texto em que o texto aparece já formatado (títulos, listas, negrito).")
        }
    }
}

/// O controle "Markdown | Formatado" dos dois editores (o da nota na página e o editor de texto), cada um com o seu identificador.
public struct MarkdownModePicker: View {
    @Binding private var mode: MarkdownEditorMode
    private let identifier: String

    public init(mode: Binding<MarkdownEditorMode>, identifier: String) {
        _mode = mode
        self.identifier = identifier
    }

    public var body: some View {
        Picker(
            String(
                localized: "Exibição do texto", bundle: #bundle,
                comment: "Nome do seletor (lido pela leitura de tela) que alterna o editor entre Markdown e Formatado."),
            selection: $mode
        ) {
            ForEach(MarkdownEditorMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .help(
            String(
                localized: "Mostrar o texto em Markdown ou formatado", bundle: #bundle,
                comment: "Dica do seletor que alterna o editor entre Markdown e Formatado.")
        )
        .accessibilityIdentifier(identifier)
    }
}

extension FocusedValues {
    /// O modo do editor de texto em foco, para o item "Mostrar formatado" do menu Formatar.
    @Entry public var markdownEditorMode: Binding<MarkdownEditorMode>?
}
