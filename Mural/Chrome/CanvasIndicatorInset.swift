import SwiftUI

extension EnvironmentValues {
    /// Altura da barra da janela sobre as páginas abertas. Elas passam por baixo dela (`ignoresSafeArea`), então a barra de rolagem
    /// do sistema nasceria sob os botões da barra, o "+" por último. Fora do mural fica em 0. O mural em si fica na área segura, e
    /// o sistema já recua a barra de rolagem dele.
    @Entry var canvasIndicatorTopInset: CGFloat = 0
}

extension View {
    /// Recua só a barra de rolagem vertical para baixo da barra da janela; o conteúdo continua passando por baixo dela.
    func canvasIndicatorInset() -> some View {
        modifier(CanvasIndicatorInset())
    }
}

private struct CanvasIndicatorInset: ViewModifier {
    @Environment(\.canvasIndicatorTopInset) private var inset

    func body(content: Content) -> some View {
        content.contentMargins(.top, inset, for: .scrollIndicators)
    }
}
