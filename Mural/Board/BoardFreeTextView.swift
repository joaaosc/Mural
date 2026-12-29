import AppKit
import MuralKit
import SwiftUI

/// Texto livre: uma anotação direto no mural, sem fundo, numa letra só. A caixa (padrão ou escolhida pela pessoa) decide onde as
/// linhas quebram; ela cresce em altura quando o texto pede (`BoardWindowSession.growFreeTextToFit`), e a letra nunca encolhe.
struct BoardFreeTextView: View {
    let freeText: BoardFreeText
    /// Tamanho mostrado agora, em pontos do mural: o do texto ou, durante o arrasto do canto, o que o arrasto dá a ele.
    let size: BoardSize
    /// A representação acessível permanece disponível quando o texto está fora da região pré-carregada.
    var rendersContent = true
    var onEdit: () -> Void
    var onDelete: (() -> Void)? = nil
    /// Move o texto por um deslocamento em pontos do mural, a alternativa ao arrasto para VoiceOver.
    var onNudge: ((CGSize) -> Void)? = nil
    /// Muda o tamanho pelo menu; `nil` esconde a ação. Recebe `nil` para voltar ao quadrado padrão.
    var onResize: ((BoardSize?) -> Void)? = nil
    /// Muda o alinhamento das linhas pelo menu; `nil` esconde a ação.
    var onAlign: ((BoardFreeText.Alignment) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isConfirmingDelete = false
    /// Sem fundo, a caixa só aparece com o ponteiro em cima: mostra onde o texto quebra e onde pegar o canto.
    @State private var isHovering = false

    /// Letra única do texto livre, em pontos do mural (o zoom do mural amplia como o resto). Um pouco acima do corpo dos cartões
    /// (13 a 14): é texto solto, sem papel por trás.
    static let fontSize: CGFloat = 15
    /// Distância entre o texto e as bordas da caixa.
    static let inset: CGFloat = 8

    /// O rótulo falado do texto livre: o próprio texto, ou "Texto livre vazio" quando não há nada escrito.
    static func accessibilityLabel(for freeText: BoardFreeText) -> String {
        freeText.text.isEmpty ? String(localized: "Texto livre vazio", comment: "Rótulo falado de um texto livre sem texto") : freeText.text
    }

    /// Altura que o texto pede numa caixa desta largura, com as margens, arredondada para cima em passos de 4 pontos (a folga
    /// cobre a diferença entre esta medida e o desenho do SwiftUI). Vazio mede o texto de exemplo.
    static func fittedHeight(of text: String, width: Double) -> Double {
        let shown = text.isEmpty ? placeholder : text
        let bounds = (shown as NSString).boundingRect(
            with: CGSize(width: max(1, width - 2 * inset), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.systemFont(ofSize: fontSize)])
        return ((bounds.height + 2 * inset + 2) / 4).rounded(.up) * 4
    }

    /// Tamanho efetivo na exibição: num mural antigo em que um texto longo foi gravado com altura menor do que o texto pede,
    /// a caixa cresce visualmente até o teto sem alterar os dados salvos no mural.
    static func displayedSize(for text: String, baseSize: BoardSize) -> BoardSize {
        let needed = min(fittedHeight(of: text, width: baseSize.width), BoardLayout.maximumFreeTextSize.height)
        guard needed > baseSize.height else { return baseSize }
        return BoardSize(width: baseSize.width, height: needed)
    }

    static func symbol(for alignment: BoardFreeText.Alignment) -> String {
        switch alignment {
        case .leading: "text.alignleft"
        case .center: "text.aligncenter"
        case .trailing: "text.alignright"
        }
    }

    static var placeholder: String {
        String(localized: "Texto livre", comment: "Espaço reservado de um texto livre ainda vazio")
    }

    var body: some View {
        // O diálogo só existe depois do pedido, como no `CardButton`: sem um diálogo preso a cada texto do mural.
        if isConfirmingDelete {
            content.confirmationDialog("Apagar este texto livre?", isPresented: $isConfirmingDelete) {
                Button("Apagar", role: .destructive) {
                    withAnimation(reduceMotion ? nil : .smooth) { onDelete?() }
                }
            }
        } else {
            content
        }
    }

    private var content: some View {
        let shownSize = Self.displayedSize(for: freeText.text, baseSize: size)
        return FreeTextBody(
            text: rendersContent ? (freeText.text.isEmpty ? Self.placeholder : freeText.text) : "", size: shownSize,
            alignment: freeText.alignment
        )
        .foregroundStyle(freeText.text.isEmpty ? .secondary : .primary)
        .contentShape(Rectangle())
        .overlay {
            if isHovering && rendersContent {
                RoundedRectangle(cornerRadius: 8).strokeBorder(.separator)
            }
        }
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(for: freeText))
        .accessibilityHint("Clique duas vezes para editar.")
        .accessibilityAction(named: "Editar", onEdit)
        .nudgeActions(onNudge)
        .onTapGesture(count: 2, perform: onEdit)
        .contextMenu {
            Button("Editar", systemImage: "pencil", action: onEdit)
            if let onAlign {
                Picker(
                    "Alinhamento", systemImage: Self.symbol(for: freeText.alignment ?? .center),
                    selection: Binding(get: { freeText.alignment ?? .center }, set: { onAlign($0) })
                ) {
                    Label("Alinhar à Esquerda", systemImage: Self.symbol(for: .leading)).tag(BoardFreeText.Alignment.leading)
                    Label("Centralizar", systemImage: Self.symbol(for: .center)).tag(BoardFreeText.Alignment.center)
                    Label("Alinhar à Direita", systemImage: Self.symbol(for: .trailing)).tag(BoardFreeText.Alignment.trailing)
                }
            }
            if let onResize {
                BoardSizeMenu(
                    sizes: BoardLayout.freeTextPresetSizes,
                    isStandard: size.width == BoardLayout.freeTextSize.width && size.height == BoardLayout.freeTextSize.height,
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    onSelect: onResize)
            }
            if onDelete != nil {
                Button("Apagar…", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
            }
        }
    }
}

/// O texto livre como ele aparece: letra única, alinhamento escolhido e nenhum corte. O mural, a capa e a imagem exportada
/// desenham por aqui, para a capa e a exportação mostrarem o que a pessoa vê no mural.
struct FreeTextBody: View {
    let text: String
    let size: BoardSize
    let alignment: BoardFreeText.Alignment?

    var body: some View {
        let shown = BoardFreeTextView.displayedSize(for: text, baseSize: size)
        Text(text)
            .font(.system(size: BoardFreeTextView.fontSize))
            .multilineTextAlignment(textAlignment)
            .padding(.horizontal, BoardFreeTextView.inset)
            .padding(.vertical, BoardFreeTextView.inset)
            .frame(width: shown.width, height: shown.height, alignment: Alignment(horizontal: horizontal, vertical: .center))
            .clipped()
    }

    private var textAlignment: TextAlignment {
        switch alignment {
        case .leading: .leading
        case .trailing: .trailing
        case .center, nil: .center
        }
    }

    private var horizontal: HorizontalAlignment {
        switch alignment {
        case .leading: .leading
        case .trailing: .trailing
        case .center, nil: .center
        }
    }
}

struct BoardFreeTextEditorView: View {
    let initialText: String
    var onSave: (String) -> Void
    var onCancel: () -> Void

    @State private var text: String

    init(initialText: String, onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.initialText = initialText
        self.onSave = onSave
        self.onCancel = onCancel
        _text = State(initialValue: initialText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Texto livre")
                .font(.headline)
            TextEditor(text: $text)
                .font(.title3)
                .frame(minHeight: 150)
                .onChange(of: text) { _, value in
                    // Só o teto: aparar a cada tecla engolia os espaços digitados; o aparo fica ao confirmar.
                    if value.count > BoardFreeText.maximumCharacters {
                        text = String(value.prefix(BoardFreeText.maximumCharacters))
                    }
                }
            HStack {
                Text("\(text.count)/\(BoardFreeText.maximumCharacters)")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(text.count) de \(BoardFreeText.maximumCharacters) caracteres")
                Spacer()
                Button("Cancelar", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Salvar") { onSave(text) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}

struct BoardFreeTextEditorRequest: Identifiable {
    let id: UUID
    let isNew: Bool
}
