import SwiftUI

/// O fundo da lista de murais: Liquid Glass do sistema, reto, da altura e da largura da lista, sem margem. A lista fica por cima do
/// mural, que passa por baixo dela e aparece refratado no vidro; a janela arredonda os cantos de fora. Com "Reduzir transparência" e
/// "Aumentar contraste", o próprio sistema deixa o vidro opaco e com borda.
struct SidebarGlass: View {
    var body: some View {
        Color.clear.glassEffect(.regular, in: .rect)
    }
}
