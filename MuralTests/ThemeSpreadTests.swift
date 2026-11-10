import CoreGraphics
import Foundation
import Testing

@testable import Mural

/// A troca de tema que se espalha a partir do ponto clicado: o pedido feito antes de trocar, a onda que só nasce se a paleta em uso
/// mudou de fato, e a conta do ponto da onda na janela.
@Suite("Troca de tema em onda")
@MainActor
struct ThemeSpreadTests {
    @Test("Sem pedido, a paleta mudar sozinha (outro mural na frente) não vira onda")
    func noRequestNoWave() {
        let spread = ThemeSpread()
        #expect(spread.consume(now: 5) == nil)
    }

    @Test("Um pedido fresco vira uma onda com o ponto e a paleta de antes, e é gasto: a seguinte não repete")
    func requestBecomesOneWave() throws {
        let spread = ThemeSpread()
        spread.request(from: CGPoint(x: 300, y: 400), previous: .warm, now: 10)
        let wave = try #require(spread.consume(now: 10.05))
        #expect(wave.screenPoint == CGPoint(x: 300, y: 400))
        #expect(wave.previous == .warm)
        #expect(wave.startedAt == 10.05)
        #expect(spread.consume(now: 10.06) == nil)
    }

    @Test("Um pedido velho não vale: a mudança de paleta veio de outra coisa")
    func staleRequestIsDropped() {
        let spread = ThemeSpread()
        spread.request(from: nil, previous: .cool, now: 10)
        #expect(spread.consume(now: 10 + ThemeSpread.requestLifetime + 0.1) == nil)
        // E o pedido velho foi descartado: não fica esperando.
        #expect(spread.consume(now: 10.1) == nil)
    }

    @Test("Um pedido novo substitui o anterior, e cada onda tem uma série diferente")
    func newRequestReplacesAndSerialsDiffer() throws {
        let spread = ThemeSpread()
        spread.request(from: CGPoint(x: 1, y: 1), previous: .warm, now: 1)
        spread.request(from: CGPoint(x: 2, y: 2), previous: .sage, now: 1.1)
        let first = try #require(spread.consume(now: 1.2))
        #expect(first.previous == .sage && first.screenPoint == CGPoint(x: 2, y: 2))

        spread.request(from: nil, previous: .sage, now: 3)
        let second = try #require(spread.consume(now: 3.1))
        #expect(second.serial != first.serial)
        #expect(second != first)
    }

    @Test("A onda vale por 0,5 s mais a folga e depois não toca mais; fica abaixo do teto de 0,5 s do efeito")
    func waveExpires() throws {
        let spread = ThemeSpread()
        spread.request(from: nil, previous: .neutral, now: 20)
        let wave = try #require(spread.consume(now: 20))
        #expect(ThemeSpread.duration <= 0.5)
        #expect(wave.isActive(at: 20))
        #expect(wave.isActive(at: 20.7))
        #expect(!wave.isActive(at: 20.9))
    }

    @Test("O ponteiro em coordenadas de tela vira ponto da janela, com a origem no canto de cima")
    func localPointFlipsTheVerticalAxis() {
        // Janela com o canto de baixo à esquerda em (100, 200), 800 × 600: a de cima fica em y = 800 na tela. As bordas de cima e da
        // direita ficam fora do retângulo (`CGRect.contains`): o último ponto de dentro é 1 pt antes delas.
        let frame = CGRect(x: 100, y: 200, width: 800, height: 600)
        #expect(ThemeSpread.localPoint(screenPoint: CGPoint(x: 100, y: 799), windowFrame: frame) == CGPoint(x: 0, y: 1))
        #expect(ThemeSpread.localPoint(screenPoint: CGPoint(x: 400, y: 500), windowFrame: frame) == CGPoint(x: 300, y: 300))
        #expect(ThemeSpread.localPoint(screenPoint: CGPoint(x: 899, y: 200), windowFrame: frame) == CGPoint(x: 799, y: 600))
    }

    @Test("Ponteiro fora da janela (a troca veio dos Ajustes) ou ausente: sem ponto, a onda sai do centro")
    func localPointIsNilOutsideTheWindow() {
        let frame = CGRect(x: 100, y: 200, width: 800, height: 600)
        #expect(ThemeSpread.localPoint(screenPoint: CGPoint(x: 50, y: 500), windowFrame: frame) == nil)
        #expect(ThemeSpread.localPoint(screenPoint: CGPoint(x: 500, y: 900), windowFrame: frame) == nil)
        #expect(ThemeSpread.localPoint(screenPoint: nil, windowFrame: frame) == nil)
    }
}
