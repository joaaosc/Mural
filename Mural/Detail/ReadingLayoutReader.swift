import MuralKit
import SwiftUI

extension EnvironmentValues {
    /// Medidas da página do cartão aberta. Sem medida (prévias, primeira passada), valem os mínimos: a página de antes.
    @Entry var readingLayout = ReadingLayout(available: .zero)
}

/// Mede a área da página do cartão e entrega as medidas às telas de detalhe pelo ambiente.
///
/// A medida fica numa view própria, e não no `RootView`: a cada passo do redimensionamento da janela só a página é refeita,
/// não o mural inteiro com as barras e os avisos.
struct ReadingLayoutReader<Content: View>: View {
    @ViewBuilder var content: Content

    @State private var layout = ReadingLayout(available: .zero)

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.readingLayout, layout)
            .onGeometryChange(for: ReadingLayout.self) { proxy in
                // Em degraus de 8 pt: arrastar a borda da janela gera uma medida por quadro, e o texto não deve refluir em todas.
                ReadingLayout(pageSize: ReadingLayout.steppedPageSize(proxy.size))
            } action: { newLayout in
                layout = newLayout
            }
    }
}
