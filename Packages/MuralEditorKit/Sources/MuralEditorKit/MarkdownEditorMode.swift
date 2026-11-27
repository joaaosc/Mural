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
        case .markdown: "Markdown"
        case .formatted: "Formatado"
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
        Picker("Exibição do texto", selection: $mode) {
            ForEach(MarkdownEditorMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .help("Mostrar o texto em Markdown ou formatado")
        .accessibilityIdentifier(identifier)
    }
}

extension FocusedValues {
    /// O modo do editor de texto em foco, para o item "Mostrar formatado" do menu Formatar.
    @Entry public var markdownEditorMode: Binding<MarkdownEditorMode>?
}
