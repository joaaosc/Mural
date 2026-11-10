import CoreGraphics
import SwiftUI
import Testing

@testable import Mural

/// A frente de luz na borda da lista lateral e do painel de leitura: a posição da borda a cada instante da animação, o envelope de
/// intensidade no tempo e o sentido do ponto mais brilhante. A parte que desenha (o shader) só se vê na tela.
@Suite("Frente de luz da borda")
struct EdgeLightFrontTests {
    @Test("A borda da lista de murais anda da borda da janela até a largura da lista")
    func leadingEdgeFollowsProgress() {
        #expect(EdgeLight.edgeX(progress: 0, extent: 240, width: 900, side: .leading) == 0)
        #expect(EdgeLight.edgeX(progress: 0.5, extent: 240, width: 900, side: .leading) == 120)
        #expect(EdgeLight.edgeX(progress: 1, extent: 240, width: 900, side: .leading) == 240)
    }

    @Test("A borda do painel de leitura anda da borda direita para dentro, espelhada")
    func trailingEdgeIsMirrored() {
        #expect(EdgeLight.edgeX(progress: 0, extent: 280, width: 900, side: .trailing) == 900)
        #expect(EdgeLight.edgeX(progress: 0.5, extent: 280, width: 900, side: .trailing) == 760)
        #expect(EdgeLight.edgeX(progress: 1, extent: 280, width: 900, side: .trailing) == 620)
    }

    @Test("Um progresso fora de 0 a 1 (o fim da mola passa um pouco) não tira a borda do caminho")
    func progressIsClamped() {
        #expect(EdgeLight.edgeX(progress: -0.2, extent: 240, width: 900, side: .leading) == 0)
        #expect(EdgeLight.edgeX(progress: 1.2, extent: 240, width: 900, side: .leading) == 240)
        #expect(EdgeLight.edgeX(progress: 1.2, extent: 280, width: 900, side: .trailing) == 620)
    }

    @Test("A luz dura menos que o teto de 0,5 s dos efeitos transitórios")
    func durationIsWithinTheCeiling() {
        #expect(EdgeLight.duration <= 0.5)
        #expect(EdgeLight.riseTime < EdgeLight.duration)
    }

    @Test("O envelope é zero antes e depois, sobe até 1 em poucos milissegundos e depois só cai")
    func envelopeRisesFastAndFallsSlowly() {
        #expect(EdgeLight.amount(at: -0.1) == 0)
        #expect(EdgeLight.amount(at: 0) == 0)
        #expect(EdgeLight.amount(at: EdgeLight.duration) == 0)
        #expect(EdgeLight.amount(at: 5) == 0)
        #expect(EdgeLight.amount(at: EdgeLight.riseTime) == 1)

        var previous = 0.0
        for step in 1...5 {
            let value = EdgeLight.amount(at: EdgeLight.riseTime * Double(step) / 5)
            #expect(value >= previous)
            previous = value
        }
        var falling = 1.0
        for step in 1...10 {
            let time = EdgeLight.riseTime + (EdgeLight.duration - EdgeLight.riseTime) * Double(step) / 10
            let value = EdgeLight.amount(at: time)
            #expect(value <= falling)
            falling = value
        }
    }

    @Test("O ponto mais brilhante anda no sentido da lista: desce ao entrar, sobe ao sair")
    func sweepFollowsDirection() {
        #expect(EdgeLight.sweep(at: 0, entering: true) == 0)
        #expect(EdgeLight.sweep(at: EdgeLight.duration, entering: true) == 1)
        #expect(EdgeLight.sweep(at: 0, entering: false) == 1)
        #expect(EdgeLight.sweep(at: EdgeLight.duration, entering: false) == 0)
        #expect(EdgeLight.sweep(at: EdgeLight.duration / 2, entering: true) == 0.5)
        // Passou do fim da luz (a animação alonga um quadro): não sai de 0 a 1.
        #expect(EdgeLight.sweep(at: 3, entering: true) == 1)
        #expect(EdgeLight.sweep(at: -1, entering: true) == 0)
    }

    @Test("O modificador começa no estado final da lista: à mostra vale 1; escondida, 0")
    @MainActor
    func modifierStartsSettled() {
        #expect(EdgeLightFront(isShown: true, extent: 240).progress == 1)
        #expect(EdgeLightFront(isShown: false, extent: 240).progress == 0)
        var front = EdgeLightFront(isShown: false, extent: 240)
        front.animatableData = 0.4
        #expect(front.progress == 0.4)
    }
}
