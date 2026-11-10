import SwiftUI

/// Legenda independente do nome do cartão, usada em qualquer cartão que tenha
/// uma legenda persistida. Mantém a edição e a apresentação separadas do corpo.
struct CardCaptionView: View {
    let caption: String?

    var body: some View {
        if let caption, !caption.isEmpty {
            Text(caption)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                // A legenda fica a 5 pt da borda: o canto dela é o do cartão menos esse recuo (uniforme, para os quatro serem iguais).
                .background(.thinMaterial, in: ConcentricRectangle(corners: Theme.insetCorners, isUniform: true))
                .padding(5)
                .allowsHitTesting(false)
        }
    }
}
