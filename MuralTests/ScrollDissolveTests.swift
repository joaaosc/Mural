import CoreGraphics
import Testing

@testable import Mural

/// A conta do esmaecimento das linhas sob os blocos fixos da lista: onde cada faixa começa e termina, sem valor negativo e sem
/// esmaecer onde não há bloco.
@Suite("Esmaecimento das linhas sob os blocos fixos")
struct ScrollDissolveTests {
    @Test("Com os dois blocos, a faixa transparente vai até a folga do bloco e a rampa vem logo depois")
    func bothBlocks() {
        let dissolve = ScrollDissolve(topInset: 120, bottomInset: 60, height: 800)
        #expect(dissolve.top == .init(clear: 120 - ScrollDissolve.topGap, ramp: ScrollDissolve.rampLength))
        #expect(dissolve.bottom == .init(clear: 60 - ScrollDissolve.bottomGap, ramp: ScrollDissolve.rampLength))
    }

    @Test("Bloco de altura zero não esmaece nada naquela borda")
    func zeroHeightBlock() {
        let onlyBottom = ScrollDissolve(topInset: 0, bottomInset: 60, height: 800)
        #expect(onlyBottom.top == .init(clear: 0, ramp: 0))
        #expect(onlyBottom.bottom.ramp == ScrollDissolve.rampLength)
        #expect(ScrollDissolve(topInset: 0, bottomInset: 0, height: 800) == ScrollDissolve())
    }

    @Test("Bloco menor que a folga: a faixa transparente fica em zero, nunca negativa")
    func blockSmallerThanTheGap() {
        let dissolve = ScrollDissolve(topInset: 3, bottomInset: 3, height: 800)
        #expect(dissolve.top.clear == 0)
        #expect(dissolve.top.ramp == ScrollDissolve.rampLength)
        #expect(dissolve.bottom.clear >= 0)
    }

    @Test("Recuo negativo ou não numérico vale como ausência de bloco", arguments: [-40, .nan, .infinity, -.infinity] as [CGFloat])
    func invalidInset(_ inset: CGFloat) {
        let dissolve = ScrollDissolve(topInset: inset, bottomInset: inset, height: 800)
        #expect(dissolve == ScrollDissolve())
    }

    @Test("Altura zero, negativa ou ainda não medida não desenha faixa", arguments: [0, -10, .nan] as [CGFloat])
    func unmeasuredHeight(_ height: CGFloat) {
        #expect(ScrollDissolve(topInset: 120, bottomInset: 60, height: height) == ScrollDissolve())
    }

    @Test("Lista mais baixa que as faixas: tudo encolhe na mesma proporção e cabe na altura")
    func shortList() {
        let dissolve = ScrollDissolve(topInset: 120, bottomInset: 60, height: 100)
        #expect(dissolve.top.total + dissolve.bottom.total <= 100 + 0.001)
        // A proporção entre as faixas se mantém.
        let full = ScrollDissolve(topInset: 120, bottomInset: 60, height: 10_000)
        let scale = dissolve.top.clear / full.top.clear
        #expect(abs(dissolve.top.ramp - full.top.ramp * scale) < 0.001)
        #expect(abs(dissolve.bottom.clear - full.bottom.clear * scale) < 0.001)
    }

    @Test("A rampa é uma curva suave: de 0 a 1, sempre crescente e com inclinação zero nas pontas")
    func rampIsEased() {
        #expect(ScrollDissolve.rampOpacity(at: 0) == 0)
        #expect(ScrollDissolve.rampOpacity(at: 1) == 1)
        #expect(ScrollDissolve.rampOpacity(at: 0.5) == 0.5)
        // Fora do intervalo, a conta fica nas pontas.
        #expect(ScrollDissolve.rampOpacity(at: -1) == 0)
        #expect(ScrollDissolve.rampOpacity(at: 2) == 1)
        // Mais baixa que a reta no começo e mais alta no fim: nada de emenda onde a faixa transparente termina.
        #expect(ScrollDissolve.rampOpacity(at: 0.1) < 0.1)
        #expect(ScrollDissolve.rampOpacity(at: 0.9) > 0.9)
        let samples = stride(from: CGFloat(0), through: 1, by: 0.05).map(ScrollDissolve.rampOpacity(at:))
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $0 <= $1 })
    }

    @Test("As folgas do repouso são a rampa menos a folga do bloco, para a primeira e a última linha ficarem inteiras")
    func restingInsetsMatchTheRamp() {
        #expect(ScrollDissolve.restingTopInset == ScrollDissolve.rampLength - ScrollDissolve.topGap)
        #expect(ScrollDissolve.restingBottomInset == ScrollDissolve.rampLength - ScrollDissolve.bottomGap)
        #expect(ScrollDissolve.restingTopInset >= 0 && ScrollDissolve.restingBottomInset >= 0)
    }

    @Test("Em nenhuma combinação de recuos e alturas aparece valor negativo ou maior que a lista")
    func neverNegativeNorTooTall() {
        for top in stride(from: CGFloat(0), through: 300, by: 20) {
            for bottom in stride(from: CGFloat(0), through: 200, by: 20) {
                for height in stride(from: CGFloat(0), through: 900, by: 60) {
                    let dissolve = ScrollDissolve(topInset: top, bottomInset: bottom, height: height)
                    #expect(dissolve.top.clear >= 0 && dissolve.top.ramp >= 0)
                    #expect(dissolve.bottom.clear >= 0 && dissolve.bottom.ramp >= 0)
                    #expect(dissolve.top.total + dissolve.bottom.total <= height + 0.001)
                }
            }
        }
    }
}
