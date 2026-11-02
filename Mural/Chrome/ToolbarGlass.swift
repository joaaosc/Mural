import SwiftUI

extension View {
    /// Cápsula de vidro própria para um item da barra que esconde o fundo compartilhado do sistema. Os botões de dentro
    /// ficam sem vidro (o estilo da barra é o sem borda), então não há vidro sobre vidro.
    func toolbarGlassCapsule() -> some View {
        buttonStyle(.borderless)
            .labelStyle(.iconOnly)
            .padding(.horizontal, 4)
            .frame(minWidth: 36, minHeight: 36)
            .glassEffect(.regular, in: .capsule)
    }
}
