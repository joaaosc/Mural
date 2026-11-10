import SwiftUI

/// A passada de luz única de uma tela que acabou de assentar: uma folha, o painel do Abrir Rápido ou o popover do tema (shader Metal
/// `muralScreenSheen`, de 0,5 s). Uma faixa suave cruza a tela na diagonal e some; nada fica em movimento depois.
///
/// A luz é uma forma própria por cima do conteúdo, que só existe na árvore enquanto toca (`TransientLayer`: sem cliques e fora da
/// acessibilidade), preenchida na forma da tela: o filtro multiplica pelo alfa dela, então a faixa não passa dos cantos. Nada do
/// conteúdo passa por filtro, então as listas e os campos do AppKit de dentro ficam como estão.
///
/// Toca UMA vez, `delay` depois de a tela nascer (o tempo de a folha entrar, como o foco do teclado das folhas). Serve a views que o
/// SwiftUI cria uma vez por apresentação (folha, popover, painel que só existe enquanto aberto): o `.task` roda uma vez e é cancelado
/// se a tela fechar antes. Não serve a uma view que o SwiftUI recria sozinho (troca de aba, rolagem): ela repetiria a passada.
struct ScreenSheen<ShapeType: Shape>: ViewModifier {
    let shape: ShapeType
    var delay: Duration = .milliseconds(350)

    /// A passada toda, em segundos (calculada: um tipo genérico não guarda propriedade estática).
    static var duration: Double { 0.5 }

    private let effects = TransientEffects()
    @Environment(\.colorScheme) private var colorScheme
    /// Sobe quando a tela assenta; a camada de luz nasce a cada mudança.
    @State private var plays = 0

    func body(content: Content) -> some View {
        let isDark: Float = colorScheme == .dark ? 1 : 0
        content
            .transientLayer(trigger: plays, duration: Self.duration, isAllowed: effects.isAllowed) { time in
                let progress = Float(time / Self.duration)
                shape
                    .fill(.black)
                    .visualEffect { [isDark] view, proxy in
                        view.colorEffect(
                            ShaderLibrary.default.muralScreenSheen(
                                .float2(proxy.size), .float(progress), .float(isDark), .color(.accentColor)))
                    }
            }
            .task {
                guard effects.isAllowed else { return }
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, effects.isAllowed else { return }
                plays &+= 1
            }
    }
}

extension View {
    /// A passada de luz de uma tela que assenta, no retângulo todo da view (folhas, que o sistema já recorta nos cantos).
    func screenSheen() -> some View {
        modifier(ScreenSheen(shape: Rectangle()))
    }

    /// A mesma passada, na forma `shape` da tela (o painel do Abrir Rápido tem cantos arredondados próprios).
    func screenSheen<ShapeType: Shape>(in shape: ShapeType) -> some View {
        modifier(ScreenSheen(shape: shape))
    }
}
