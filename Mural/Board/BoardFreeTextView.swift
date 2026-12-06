import AppKit
import MuralKit
import SwiftUI

/// Texto livre desenhado como uma superfície independente dos cartões: um quadrado de 180 pontos ou o tamanho que a pessoa
/// escolheu.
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

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isConfirmingDelete = false

    /// Letra do texto na caixa padrão.
    private static let standardFontSize: CGFloat = 20

    /// O rótulo falado do texto livre: o próprio texto, ou "Texto livre vazio" quando não há nada escrito.
    static func accessibilityLabel(for freeText: BoardFreeText) -> String {
        freeText.text.isEmpty ? String(localized: "Texto livre vazio", comment: "Rótulo falado de um texto livre sem texto") : freeText.text
    }

    /// Tamanho da letra de um texto livre mostrado em `size`: 20 pontos na caixa padrão e, a partir daí, proporcional ao tamanho
    /// (`BoardLayout.contentScale`). A capa usa a mesma conta para desenhar o texto como o mural.
    static func fontSize(for size: BoardSize) -> CGFloat {
        standardFontSize
            * BoardLayout.contentScale(
                width: size.width, height: size.height,
                defaultWidth: BoardLayout.freeTextSize.width, defaultHeight: BoardLayout.freeTextSize.height)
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
        Text(
            rendersContent
                ? (freeText.text.isEmpty
                    ? String(localized: "Texto livre", comment: "Espaço reservado de um texto livre ainda vazio") : freeText.text) : ""
        )
        .font(.system(size: Self.fontSize(for: size), weight: .regular, design: .default))
        .multilineTextAlignment(.center)
        // O conteúdo continua limitado no domínio a 280 caracteres; o limite
        // visual mantém a anotação dentro da caixa em vez de alterar
        // sua proporção quando o texto é longo.
        .lineLimit(10)
        .minimumScaleFactor(0.65)
        .frame(
            width: size.width,
            height: size.height,
            alignment: .center
        )
        .clipped()
        .contentShape(Rectangle())
        .background {
            if rendersContent {
                RoundedRectangle(cornerRadius: 24)
                    .fill(reduceTransparency ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor)) : AnyShapeStyle(.regularMaterial))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(for: freeText))
        .accessibilityHint("Clique duas vezes para editar.")
        .accessibilityAction(named: "Editar", onEdit)
        .nudgeActions(onNudge)
        .onTapGesture(count: 2, perform: onEdit)
        .contextMenu {
            Button("Editar", systemImage: "pencil", action: onEdit)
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
