import SwiftUI

/// A conta do esmaecimento das linhas que rolam sob os blocos fixos de um painel de vidro (o seletor e a busca em cima, a contagem
/// embaixo). Cada borda tem uma faixa totalmente transparente (`clear`, de onde o bloco começa até pouco antes do primeiro controle)
/// e, logo depois dela, uma rampa (`ramp`) que leva as linhas de transparentes a inteiras.
///
/// Função pura, sem SwiftUI: a máscara só a desenha. Nunca devolve valor negativo, e um bloco de altura zero (sem barra naquela
/// borda) não esmaece nada.
nonisolated struct ScrollDissolve: Equatable, Sendable {
    /// Uma borda da lista: `clear` pontos totalmente transparentes a partir dela e, depois, `ramp` pontos de esmaecimento.
    nonisolated struct Edge: Equatable, Sendable {
        var clear: CGFloat = 0
        var ramp: CGFloat = 0

        var total: CGFloat { clear + ramp }
    }

    var top = Edge()
    var bottom = Edge()

    /// Comprimento do esmaecimento: o bastante para a linha se dissolver sem parecer cortada (uma linha selecionada, com
    /// preenchimento, não vira uma tarja cortada), curto para a lista não ficar apagada.
    static let rampLength: CGFloat = 24
    /// Quanto da folga do bloco de cima (o vão entre o campo de busca e a borda do bloco) fica sem linha nenhuma: as linhas
    /// chegam a zero na borda de baixo do último controle, e não depois dela.
    static let topGap: CGFloat = 8
    /// O mesmo embaixo: a rampa termina na borda de cima do rodapé, e o primeiro controle dele começa 10 pt abaixo (o divisor da
    /// seção de música, quando existe, fica exatamente na borda).
    static let bottomGap: CGFloat = 0

    /// A folga que o conteúdo da rolagem deixa junto de cada bloco para a primeira e a última linha ficarem inteiras no repouso:
    /// a rampa inteira menos a folga que o próprio bloco já traz.
    static var restingTopInset: CGFloat { rampLength - topGap }
    static var restingBottomInset: CGFloat { rampLength - bottomGap }

    /// A opacidade da rampa a `fraction` (0 a 1) do caminho: uma curva suave (3t² − 2t³), com inclinação zero nas duas pontas. A
    /// reta começava a clarear de um golpe na borda da faixa transparente e deixava uma emenda visível.
    static func rampOpacity(at fraction: CGFloat) -> CGFloat {
        let t = min(max(fraction, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// A rampa como degradê (de transparente a inteiro); a de baixo é a mesma, espelhada.
    fileprivate static let rampGradient = Gradient(
        stops: (0...8).map { step in
            let fraction = CGFloat(step) / 8
            return .init(color: .black.opacity(rampOpacity(at: fraction)), location: fraction)
        })

    /// - Parameters:
    ///   - topInset: a altura que o bloco de cima ocupa na lista (o recuo de cima do conteúdo que rola), da borda da lista até a
    ///     borda de baixo do bloco; 0 sem bloco.
    ///   - bottomInset: o mesmo embaixo.
    ///   - height: a altura da lista. Se as faixas não cabem nela, todas encolhem na mesma proporção.
    init(topInset: CGFloat, bottomInset: CGFloat, height: CGFloat) {
        top = Self.edge(inset: topInset, gap: Self.topGap)
        bottom = Self.edge(inset: bottomInset, gap: Self.bottomGap)
        let total = top.total + bottom.total
        guard height.isFinite, height > 0 else {
            top = Edge()
            bottom = Edge()
            return
        }
        guard total > height else { return }
        let scale = height / total
        top = Edge(clear: top.clear * scale, ramp: top.ramp * scale)
        bottom = Edge(clear: bottom.clear * scale, ramp: bottom.ramp * scale)
    }

    init() {}

    /// Faixas dadas direto, para uma lista que não rola sob bloco nenhum (a rampa de baixo de uma folha).
    init(top: Edge, bottom: Edge) {
        self.top = top
        self.bottom = bottom
    }

    /// Sem bloco (recuo zero, negativo ou não numérico) não há esmaecimento; com bloco, o recuo menos a folga fica transparente.
    private static func edge(inset: CGFloat, gap: CGFloat) -> Edge {
        guard inset.isFinite, inset > 0.5 else { return Edge() }
        return Edge(clear: max(0, inset - gap), ramp: rampLength)
    }
}

/// O que a máscara precisa saber da rolagem. Só muda quando o recuo ou a altura mudam (bloco de cima com ou sem ficha de filtro,
/// modo Desenhar, janela redimensionada), nunca a cada quadro da rolagem.
private struct ScrollDissolveInputs: Equatable {
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    var height: CGFloat = 0
}

/// A máscara de opacidade: de cima para baixo, a faixa transparente, a rampa, o miolo inteiro, a rampa e a faixa transparente.
private struct ScrollDissolveMask: View {
    let layout: ScrollDissolve

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: layout.top.clear)
            LinearGradient(gradient: ScrollDissolve.rampGradient, startPoint: .top, endPoint: .bottom)
                .frame(height: layout.top.ramp)
            Color.black
            LinearGradient(gradient: ScrollDissolve.rampGradient, startPoint: .bottom, endPoint: .top)
                .frame(height: layout.bottom.ramp)
            Color.clear.frame(height: layout.bottom.clear)
        }
    }
}

private struct ScrollDissolveModifier: ViewModifier {
    @State private var inputs = ScrollDissolveInputs()

    func body(content: Content) -> some View {
        content
            // O recuo do conteúdo que rola é a altura que os blocos fixos (`safeAreaBar`) tomam da lista: a máscara acompanha o
            // bloco sem número fixo. A transformação só devolve valor diferente quando o recuo ou a altura mudam; a rolagem em si
            // não grava estado.
            .onScrollGeometryChange(for: ScrollDissolveInputs.self) { geometry in
                // `containerSize` já desconta os recuos: a altura da lista inteira é a soma dos três.
                ScrollDissolveInputs(
                    topInset: geometry.contentInsets.top, bottomInset: geometry.contentInsets.bottom,
                    height: geometry.containerSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom)
            } action: { _, new in
                inputs = new
            }
            .mask {
                ScrollDissolveMask(
                    layout: ScrollDissolve(topInset: inputs.topInset, bottomInset: inputs.bottomInset, height: inputs.height)
                )
                // Sem isto a máscara ficaria na área segura (como um `overlay`), deslocada pela altura dos blocos: o esmaecimento
                // cairia abaixo de onde as linhas chegam ao bloco (medido em 10/11).
                .ignoresSafeArea()
            }
    }
}

extension View {
    /// Dissolve as linhas de uma `ScrollView` perto dos blocos fixos de cima e de baixo (`safeAreaBar`), em vez de deixá-las
    /// passar nítidas por baixo do campo de busca e dos botões. O efeito de borda de rolagem do sistema não desenha nada neste
    /// macOS (medido em 09 e 10/11), e um material fosco por baixo dos blocos escondia o mural que o vidro refrata. Aplica-se na
    /// própria `ScrollView`; os blocos ficam direto sobre o vidro do painel.
    func dissolvesUnderFixedBars() -> some View {
        modifier(ScrollDissolveModifier())
    }
}

extension View {
    /// Só a rampa de baixo, para uma lista que termina num rodapé sem vidro por cima (as folhas dos apps): a última linha se
    /// dissolve em vez de ser cortada pela linha do rodapé. Não mede nada e não mexe nas margens.
    func dissolvesAtBottomEdge(_ length: CGFloat = ScrollDissolve.rampLength) -> some View {
        mask {
            ScrollDissolveMask(layout: ScrollDissolve(top: .init(), bottom: .init(clear: 0, ramp: length)))
        }
    }
}
