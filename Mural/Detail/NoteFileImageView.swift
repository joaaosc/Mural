import MuralKit
import StretchText
import StretchTextUI
import SwiftUI

/// A imagem de arquivo de uma nota, na fração da coluna que o título Markdown (`"50%"`) manda.
///
/// Com sessão e mural editável (a página de leitura), ganha a alça de redimensionar, o menu "Tamanho" e as ações de
/// acessibilidade; sem sessão (cartão do mural, prévias), só desenha na fração.
struct NoteFileImageView: View {
    let image: MarkdownImage
    let item: BoardItem
    let url: URL
    let aspectRatio: CGFloat
    let maxPixelSize: Int
    let session: BoardWindowSession?

    /// Largura ao vivo durante o arrasto, em %. Só vira texto ao soltar. `@GestureState` volta a `nil` sozinho se o gesto for
    /// interrompido (mural só para ver, nota em edição, cancelamento do sistema): a imagem não fica presa na largura do arrasto.
    @GestureState private var dragPercent: Int?
    @State private var isHovering = false
    @State private var columnWidth: CGFloat = 0

    private static let columnSpace = "noteImageColumn"
    private static let presets: [(title: String, percent: Int)] = [
        (String(localized: "Pequena (25 %)", comment: "Tamanho de uma imagem na nota, no menu Tamanho"), 25),
        (String(localized: "Média (50 %)", comment: "Tamanho de uma imagem na nota, no menu Tamanho"), 50),
        (String(localized: "Grande (75 %)", comment: "Tamanho de uma imagem na nota, no menu Tamanho"), 75),
        (String(localized: "Largura Total", comment: "Tamanho de uma imagem na nota, no menu Tamanho"), 100),
    ]
    /// Passo das ações de VoiceOver.
    private static let accessibilityStep = 25

    private var storedPercent: Int {
        Int((NoteImageMarkup.sizeFraction(of: image) * 100).rounded())
    }

    private var percent: Int { dragPercent ?? storedPercent }

    /// Mural editável, página aberta e sem edição do corpo em andamento.
    private var isResizable: Bool {
        guard let session else { return false }
        return session.canEdit && session.editingItemID != item.id
    }

    var body: some View {
        FractionWidthLayout(fraction: Double(percent) / 100) {
            picture
        }
        .coordinateSpace(.named(Self.columnSpace))
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            columnWidth = $0
        }
    }

    @ViewBuilder
    private var picture: some View {
        let base = Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                ThumbnailView(url: url, kind: .image, maxPixelSize: maxPixelSize, contentMode: .fit)
            }
            .clipShape(.rect(cornerRadius: Theme.cardCorner))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityAddTraits(.isImage)
        // Um ramo só: trocar de estrutura recriaria a miniatura (pisca e recarrega) ao alternar leitura/edição.
        base
            .accessibilityActions {
                if isResizable {
                    Button("Aumentar imagem") { apply(percent + Self.accessibilityStep) }
                    Button("Diminuir imagem") { apply(percent - Self.accessibilityStep) }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isResizable, isHovering || dragPercent != nil {
                    handle
                }
            }
            .onHover { isHovering = $0 }
            .contextMenu {
                if isResizable { sizeMenu }
            }
    }

    private var accessibilityText: String {
        let name = image.alt.isEmpty ? String(localized: "Imagem", comment: "Fala de uma imagem da nota sem texto alternativo") : image.alt
        return percent < 100
            ? String(
                localized: "\(name), \(percent) % da largura",
                comment: "Fala de uma imagem da nota. Os valores são o nome e a porcentagem da largura da página.")
            : name
    }

    private var sizeMenu: some View {
        Menu("Tamanho") {
            ForEach(Self.presets, id: \.percent) { preset in
                Button {
                    apply(preset.percent)
                } label: {
                    if preset.percent == storedPercent {
                        Label(preset.title, systemImage: "checkmark")
                    } else {
                        Text(preset.title)
                    }
                }
            }
        }
    }

    /// A alça do canto de baixo à direita. A imagem é centralizada, então a borda direita anda metade da variação da
    /// largura: o arrasto vale o dobro para o canto acompanhar o ponteiro.
    private var handle: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(width: 24, height: 24)
            .roundCardButtonBackground()
            .padding(6)
            .contentShape(.rect)
            .pointerStyle(.frameResize(position: .bottomTrailing))
            .gesture(resizeGesture)
            .accessibilityHidden(true)
    }

    private var resizeGesture: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.columnSpace))
            .updating($dragPercent) { value, state, _ in
                state = draggedPercent(for: value)
            }
            .onEnded { value in
                guard isResizable else { return }
                apply(draggedPercent(for: value))
            }
    }

    private func draggedPercent(for value: DragGesture.Value) -> Int {
        guard columnWidth > 0 else { return storedPercent }
        let delta = 2 * value.translation.width / columnWidth * 100
        return NoteImageMarkup.clampedPercent(storedPercent + Int(delta.rounded()))
    }

    /// Grava pela sessão, que registra o desfazer, e anuncia o resultado; nada muda se o tamanho é o mesmo.
    private func apply(_ newPercent: Int) {
        let target = NoteImageMarkup.clampedPercent(newPercent)
        if target == storedPercent {
            // Só os pedidos que passaram da faixa (botões de VoiceOver) merecem aviso de limite.
            if newPercent > target {
                AccessibilityNotification.Announcement(
                    String(localized: "A imagem já está no tamanho máximo", comment: "Aviso falado ao tentar aumentar uma imagem no limite")
                ).post()
            }
            if newPercent < target {
                AccessibilityNotification.Announcement(
                    String(localized: "A imagem já está no tamanho mínimo", comment: "Aviso falado ao tentar diminuir uma imagem no limite")
                ).post()
            }
            return
        }
        if session?.resizeNoteImage(item.id, source: image.source, toPercent: target) == true {
            AccessibilityNotification.Announcement(
                String(
                    localized: "Imagem em \(target) % da largura",
                    comment: "Aviso falado depois de redimensionar uma imagem da nota; o valor é a porcentagem")
            ).post()
        }
    }
}

/// Dá ao filho a fração da largura oferecida e o centraliza; a altura vem da proporção do filho.
private struct FractionWidthLayout: Layout {
    var fraction: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        guard let width = proposal.width else { return child.sizeThatFits(proposal) }
        let height = child.sizeThatFits(ProposedViewSize(width: width * fraction, height: nil)).height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top,
            proposal: ProposedViewSize(width: bounds.width * fraction, height: nil))
    }
}
