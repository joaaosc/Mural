import SwiftUI

/// Mensagem de erro de folha ou de aviso: o ícone é vermelho e o texto fica na cor primária. Texto pequeno em vermelho chega a
/// ~3,6:1 no claro, abaixo dos 4,5:1 que o contraste pede; o ícone (triângulo) também diz "erro" pela forma, então a mensagem não
/// depende só da cor ("Diferenciar sem cor"). O tamanho da letra vem de quem usa (`.font`).
struct ErrorMessageLabel: View {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        Label {
            Text(message).foregroundStyle(.primary)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
