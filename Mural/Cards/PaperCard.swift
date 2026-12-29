import MuralEditorKit
import MuralKit
import StretchText
import StretchTextUI
import SwiftUI

extension BoardItem {
    /// Só uma primeira linha inteira pode substituir um título automático.
    var bodyAfterMatchingTitle: Substring? {
        guard !title.isEmpty, !titleSetByUser, let text, text.hasPrefix(title) else { return nil }
        let rest = text.dropFirst(title.count)
        guard rest.isEmpty || rest.first?.isNewline == true else { return nil }
        return rest
    }
}

/// Nota de texto em miniatura: uma folha com título e o começo do corpo.
///
/// O quadro é o que o layout dá ao cartão (no mural, na prévia de pasta, na pasta aberta e na capa): uma nota longa não vaza
/// dele. Quando o texto não cabe, as últimas linhas esmaecem e um selo no canto diz quantas ficaram de fora.
struct PaperCard: View {
    let title: String
    /// Cor da tag do cartão; tinge o papel sem deixá-lo transparente.
    var tint: TagColor? = nil
    var tags: [String] = []
    var caption: String?
    /// Guarda no alto do papel o lugar do botão do StretchText (`NoteFoldToggle`), que o `CardButton` põe por cima.
    var showsFoldToggle = false
    /// A dobra do corpo e as linhas que ficaram de fora dela, para a área do texto de tamanho dado; `nil` quando a nota não
    /// tem corpo. Recebe o tamanho porque quanto cabe depende do quadro, e só se dobra o começo que cabe nele.
    let preview: (CGSize) -> NoteCardPreview.Folded?

    /// A cor do papel tingido só chega pela tinta: com "Diferenciar sem cor" entra a bolinha com o símbolo da cor (a dos outros
    /// cartões, `ColorTagDot`).
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    /// Evita mostrar a primeira linha duas vezes, sem editar a nota ou mudar a exportação.
    static func previewItem(_ item: BoardItem) -> BoardItem {
        guard let rest = item.bodyAfterMatchingTitle else { return item }
        var preview = item
        // Preserva os índices das frases e evita copiar uma nota longa a cada atualização do cartão.
        if item.keySentences != nil || rest.utf8.count > 16_384 {
            preview.title = ""
        } else {
            preview.text = rest.isEmpty ? nil : String(rest.drop(while: \.isNewline))
        }
        return preview
    }

    var body: some View {
        VStack(spacing: 0) {
            page.padding(3)
            CardTagsRow(tags: tags)
            CardCaptionView(caption: caption)
        }
        .paperSheet(tint: tint?.color)
        .colorTagDot(differentiateWithoutColor ? tint : nil)
    }

    private var page: some View {
        GeometryReader { proxy in
            let inset = showsFoldToggle && title.isEmpty ? NoteFoldToggle.side : 0
            let folded = preview(CGSize(width: proxy.size.width, height: max(0, proxy.size.height - inset)))
            VStack(alignment: .leading, spacing: 5) {
                if !title.isEmpty {
                    if showsFoldToggle {
                        PaperCardFoldAwareTitle(title: title, maxWidth: proxy.size.width)
                            .layoutPriority(1)
                    } else {
                        Text(title)
                            .font(CardType.noteTitle)
                            .lineLimit(2)
                            .layoutPriority(1)
                    }
                    if folded != nil {
                        Rectangle().fill(.primary.opacity(0.22)).frame(height: 1)
                            .accessibilityHidden(true)
                    }
                } else if showsFoldToggle {
                    PaperCardFoldExtraTopSpacer()
                }
                if let folded {
                    NoteBody(folded: folded)
                        .padding(.bottom, folded.isCut ? NoteCardPreview.sealHeight : 0)
                }
            }
            .padding(.top, inset)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) {
                if let folded, folded.isCut {
                    NoteMoreLinesSeal(hiddenLines: folded.hiddenLines, tint: tint)
                }
            }
        }
    }
}

/// View-folha para o título da nota quando o botão do StretchText está presente: só ela lê `canvasZoom`, evitando reavaliar
/// o corpo do `PaperCard` e a prévia dobrada durante o zoom, enquanto impede que o controle expandido cubra o título em 40%.
private struct PaperCardFoldAwareTitle: View {
    let title: String
    let maxWidth: CGFloat

    @Environment(\.canvasZoom) private var canvasZoom

    var body: some View {
        let reserved = min(NoteFoldToggle.effectiveSide(atZoom: canvasZoom), max(NoteFoldToggle.side, maxWidth * 0.45))
        Text(title)
            .font(CardType.noteTitle)
            .lineLimit(2)
            .padding(.leading, reserved)
            .frame(minHeight: max(0, reserved - 4), alignment: .leading)
    }
}

/// Completa o recuo superior de notas sem título quando o botão do StretchText cresce em zoom baixo, sem ler `canvasZoom` no corpo do cartão.
private struct PaperCardFoldExtraTopSpacer: View {
    @Environment(\.canvasZoom) private var canvasZoom

    var body: some View {
        let extra = max(0, NoteFoldToggle.effectiveSide(atZoom: canvasZoom) - NoteFoldToggle.side)
        if extra > 0 {
            Color.clear.frame(height: extra)
        }
    }
}

/// O corpo da nota, no que sobra do quadro depois do título. Quando a nota é longa, as últimas linhas esmaecem.
private struct NoteBody: View {
    let folded: NoteCardPreview.Folded

    var body: some View {
        Group {
            if LaTeXMath.containsMath(in: folded.fold.segmentation.source) {
                MarkdownMathView(result: folded.fold)
                    .mathFontMetrics(.paperCard)
            } else {
                StretchMarkdownView(result: folded.fold, state: StretchState(document: folded.fold.document))
            }
        }
        .stretchMarkdownStyle(.paperCard)
        .foregroundStyle(.primary)
        .fixedSize(horizontal: false, vertical: true)
        // `minHeight: 0` deixa o quadro ser menor que o texto. Sem ele, o quadro cresce com o Markdown inteiro, o `clipped`
        // não tem o que cortar e a nota vaza do cartão.
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .modifier(BottomFade(isCut: folded.isCut))
    }
}

/// Esmaece as últimas linhas, só quando a nota foi cortada. Uma nota que cabe inteira não paga a máscara; a troca de ramo
/// acontece só quando o texto passa a caber ou deixa de caber, e recria apenas o corpo, não o cartão.
private struct BottomFade: ViewModifier {
    let isCut: Bool

    /// Uma linha de transição até o selo.
    private static let fadeHeight: CGFloat = 16

    func body(content: Content) -> some View {
        if isCut {
            content.mask(alignment: .top) {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.fadeHeight)
                }
            }
        } else {
            content
        }
    }
}

/// O selo "+N linhas" no canto de uma nota cortada. O fundo é sólido, na cor do papel, e o texto usa a tinta principal: um material
/// poderia não desenhar sob o filtro que esmaece os cartões.
private struct NoteMoreLinesSeal: View {
    let hiddenLines: Int
    let tint: TagColor?

    var body: some View {
        Text("+\(hiddenLines) linhas", comment: "Selo no canto de uma nota cortada; o valor é quantas linhas ficaram de fora")
            .font(CardType.caption.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background {
                ThemeFill(\.paper, in: Capsule())
                    .overlay {
                        if let tint {
                            Capsule().fill(tint.color.opacity(Theme.tagWash))
                        }
                    }
            }
            .accessibilityLabel("Mais \(hiddenLines) linhas")
            .accessibilityIdentifier("note-more-lines")
    }
}

#if DEBUG
/// A dobra de um texto, do jeito que o cartão a pede, para as prévias.
private func previewFold(_ text: String, hiddenLines: Int = 0) -> (CGSize) -> NoteCardPreview.Folded? {
    let fold = NoteFolding.unfolded(text)
    return { _ in NoteCardPreview.Folded(fold: fold, hiddenLines: hiddenLines) }
}

#Preview {
    HStack(spacing: 24) {
        PaperCard(
            title: "Design Philosophy",
            preview: previewFold(
                "A design philosophy is a set of values that guides choices. Clarity before ornament. Light before furniture."))
        PaperCard(
            title: "Visita",
            preview: previewFold(
                """
                ## Segunda

                A visita é de manhã. Medir a parede norte. Levar as amostras de **tecido**.

                - [x] Pedir as luminárias
                - [ ] Revisar a planta
                """))
    }
    .frame(width: 510, height: 240)
    .padding(40)
    .background(Theme.canvas)
}

/// Uma nota longa, cortada: degradê nas últimas linhas e o selo no canto.
private let longNote = (1...14).map { "Parágrafo \($0) com texto razoável. Mais uma frase para dobrar." }.joined(separator: "\n\n")

#Preview("Nota longa", traits: .fixedLayout(width: 360, height: 220)) {
    HStack(spacing: 24) {
        PaperCard(title: "Diário de obra", preview: previewFold(longNote, hiddenLines: 31))
            .frame(width: 240, height: 240)
        PaperCard(title: "Diário de obra", tint: .blue, preview: previewFold(longNote, hiddenLines: 1))
            .frame(width: 240, height: 240)
    }
    .padding(40)
    .background(Theme.canvas)
}

/// Três notas com tag de cor, lado a lado, para conferir quanto a cor tinge o papel.
private struct TintedPaperCards: View {
    var body: some View {
        HStack(spacing: 16) {
            ForEach([TagColor.red, .green, .blue]) { color in
                PaperCard(
                    title: color.displayName,
                    tint: color,
                    preview: previewFold("Clarity before ornament. Light before furniture.")
                )
                .frame(width: 240, height: 240)
            }
        }
        .padding(24)
        .background(Theme.canvas)
    }
}

#Preview("Com cor", traits: .fixedLayout(width: 500, height: 160)) {
    TintedPaperCards()
}

#Preview("Com cor no escuro", traits: .fixedLayout(width: 500, height: 160)) {
    TintedPaperCards()
        .preferredColorScheme(.dark)
}
#endif
