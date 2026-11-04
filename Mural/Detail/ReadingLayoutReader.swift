import MuralKit
import SwiftUI

extension EnvironmentValues {
    /// Medidas da página do cartão aberta. Sem medida (prévias, primeira passada), valem os mínimos: a página de antes.
    @Entry var readingLayout = ReadingLayout(available: .zero)
}

/// A medida da página que as telas de detalhe usam, congelável. Durante a animação da barra lateral a largura da página muda a
/// cada quadro; a coluna da nota (62 % da largura, entre 600 e 1.100 pt) mudaria umas 15 vezes em 0,25 s, e cada uma refaz o
/// layout do `NSTextView` da nota inteira. Congelada, a medida em uso fica parada e, no fim, vale a última medida.
struct ReadingLayoutHold {
    /// A última medida recebida; `nil` antes da primeira.
    private(set) var measured: ReadingLayout?
    private var frozen: ReadingLayout?

    /// A medida em uso: a congelada, se houver; senão a mais recente; sem nenhuma, a vazia (valem os mínimos).
    var layout: ReadingLayout { frozen ?? measured ?? ReadingLayout(available: .zero) }

    mutating func measure(_ layout: ReadingLayout) {
        measured = layout
    }

    /// Ligar prende a medida de agora; desligar devolve a mais recente. Sem nenhuma medida ainda não há o que prender: a primeira
    /// medida da página nunca espera.
    mutating func setFrozen(_ isFrozen: Bool) {
        frozen = isFrozen ? measured : nil
    }
}

/// Mede a área da página do cartão e entrega as medidas às telas de detalhe pelo ambiente.
///
/// A medida fica numa view própria, e não no `RootView`: a cada passo do redimensionamento da janela só a página é refeita,
/// não o mural inteiro com as barras e os avisos.
struct ReadingLayoutReader<Content: View>: View {
    @ViewBuilder var content: Content

    @Environment(\.isSidebarTransitioning) private var isSidebarTransitioning
    @State private var hold = ReadingLayoutHold()

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.readingLayout, hold.layout)
            .onGeometryChange(for: ReadingLayout.self) { proxy in
                // Em degraus de 8 pt: arrastar a borda da janela gera uma medida por quadro, e o texto não deve refluir em todas.
                ReadingLayout(pageSize: ReadingLayout.steppedPageSize(proxy.size))
            } action: { newLayout in
                hold.measure(newLayout)
            }
            // Sem `initial`: uma página que abre no meio da animação usa a primeira medida na hora.
            .onChange(of: isSidebarTransitioning) { _, transitioning in
                hold.setFrozen(transitioning)
            }
    }
}
