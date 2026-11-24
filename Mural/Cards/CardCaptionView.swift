import MuralKit
import SwiftUI

extension BoardItem {
    /// O título que a faixa do cartão mostra: só o de foto e vídeo que a pessoa deu (o automático vem do nome do arquivo).
    var shownMediaTitle: String? {
        guard titleSetByUser, kind == .image || kind == .video, !title.isEmpty else { return nil }
        return title
    }

    /// Título e legenda inteiros, para a dica do cartão: a faixa corta a legenda em duas linhas e não recebe o ponteiro.
    var captionHelp: String? {
        let parts = [shownMediaTitle, caption].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    /// A faixa do cartão (título dado pela pessoa e/ou legenda) está à mostra: o selo de vídeo sai de baixo dela.
    var hasCaptionStrip: Bool { shownMediaTitle != nil || caption?.isEmpty == false }
}

/// Legenda independente do nome do cartão, usada em qualquer cartão que tenha
/// uma legenda persistida. Mantém a edição e a apresentação separadas do corpo.
/// Foto e vídeo com título dado pela pessoa dividem a mesma faixa: o título em negrito e a legenda embaixo.
struct CardCaptionView: View {
    var title: String? = nil
    let caption: String?

    var body: some View {
        let caption = caption?.isEmpty == false ? caption : nil
        if title != nil || caption != nil {
            VStack(alignment: .leading, spacing: 1) {
                if let title {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .lineLimit(2)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            // A legenda fica a 5 pt da borda: o canto dela é o do cartão menos esse recuo (uniforme, para os quatro serem iguais).
            .background(.thinMaterial, in: ConcentricRectangle(corners: Theme.insetCorners, isUniform: true))
            .padding(5)
            // O título inteiro, quando o corte no meio o encurtou (a dica vem do botão do cartão, pois a faixa não recebe o ponteiro).
            .allowsHitTesting(false)
        }
    }
}
