import MuralKit
import SwiftUI

/// Entrada da prévia de pasta: os cartões surgem a partir da borda da pasta, com uma borda suave que corre para longe dela
/// (shader Metal `muralPeekReveal`): da esquerda para a direita quando a prévia abre à direita, da direita para a esquerda
/// quando abre à esquerda, de cima para baixo embaixo e de baixo para cima em cima.
///
/// O filtro só existe durante a entrada; com a prévia parada, nada é filtrado.
struct PeekReveal: Transition {
    /// O lado da pasta em que a prévia abre.
    var side: FolderPeekPlacement.Side = .trailing

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(PeekRevealEffect(progress: phase.isIdentity ? 1 : 0, side: side))
    }

    /// O ponto da prévia que fica de frente para a pasta: é de onde a prévia cresce.
    static func anchor(for side: FolderPeekPlacement.Side) -> UnitPoint {
        switch side {
        case .trailing: .leading
        case .leading: .trailing
        case .below: .top
        case .above: .bottom
        }
    }
}

/// Máscara animável da revelação: 0 esconde tudo e 1 mostra tudo.
@Animatable
struct PeekRevealEffect: ViewModifier {
    var progress: Double
    @AnimatableIgnored var side: FolderPeekPlacement.Side = .trailing
    @AnimatableIgnored @Environment(\.visualEffectsLevel) private var level

    /// Largura da borda suave, em pontos.
    private static let feather: Float = 64
    /// Folga em volta da prévia para o filtro não cortar as sombras dos cartões.
    private static let bleed: CGFloat = 16

    /// Sentido em que a borda anda: para longe da pasta.
    private var direction: SIMD2<Float> {
        switch side {
        case .trailing: SIMD2(1, 0)
        case .leading: SIMD2(-1, 0)
        case .below: SIMD2(0, 1)
        case .above: SIMD2(0, -1)
        }
    }

    func body(content: Content) -> some View {
        content
            .padding(Self.bleed)
            .visualEffect { [progress, direction, feather = Self.feather, isEnabled = level != .off] content, proxy in
                content.colorEffect(
                    ShaderLibrary.default.muralPeekReveal(
                        .float2(proxy.size),
                        .float2(direction.x, direction.y),
                        .float(feather),
                        .float(Float(progress))
                    ),
                    isEnabled: isEnabled && progress < 1
                )
            }
            .padding(-Self.bleed)
    }
}

#Preview("Revelação da prévia nos quatro lados") {
    @Previewable @State var isShown = false

    VStack(alignment: .leading, spacing: 20) {
        Grid(horizontalSpacing: 24, verticalSpacing: 24) {
            GridRow {
                sample(.trailing, isShown: isShown)
                sample(.leading, isShown: isShown)
            }
            GridRow {
                sample(.below, isShown: isShown)
                sample(.above, isShown: isShown)
            }
        }

        Button(isShown ? "Esconder" : "Mostrar") {
            withAnimation(.smooth(duration: 0.6)) { isShown.toggle() }
        }
    }
    .padding(40)
    .background(Theme.canvas)
}

/// Três cartões que entram pelo lado `side`, com a mesma combinação de transições do mural.
@MainActor
private func sample(_ side: FolderPeekPlacement.Side, isShown: Bool) -> some View {
    VStack(alignment: .leading, spacing: 6) {
        Text(side.rawValue).font(.caption)
        ZStack(alignment: PeekReveal.anchor(for: side) == .leading ? .leading : .center) {
            if isShown {
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: Theme.mediaCorner)
                            .fill(.orange.gradient)
                            .frame(width: 72, height: 96)
                            .cardShadow()
                    }
                }
                .transition(
                    AnyTransition(PeekReveal(side: side)).combined(with: .scale(scale: 0.85, anchor: PeekReveal.anchor(for: side))))
            }
        }
        .frame(width: 260, height: 110)
    }
}
