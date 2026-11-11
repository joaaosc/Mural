import CoreGraphics
import Foundation
import SwiftUI
import Testing

@testable import Mural

/// O foco de luz de quando a busca leva a um cartão: o estado da revelação (qual cartão, quando começa e termina) e a conta do
/// quadro do alvo na tela.
@Suite("Foco de luz da busca")
@MainActor
struct RevealSpotlightTests {
    private let frame = CGRect(x: 100, y: 80, width: 200, height: 120)

    @Test("Começar guarda o alvo e o quadro com a folga do recorte; vale por 0,6 s mais a folga e depois não toca mais")
    func startKeepsTargetAndWindow() throws {
        let spotlight = RevealSpotlight()
        let id = UUID()
        spotlight.start(target: id, frame: frame, reduceMotion: false, now: 10)

        let focus = try #require(spotlight.focus)
        #expect(focus.target == id)
        #expect(focus.frame == frame.insetBy(dx: -RevealSpotlight.inset, dy: -RevealSpotlight.inset))
        #expect(focus.isActive(at: 10))
        #expect(focus.isActive(at: 10.8))
        #expect(!focus.isActive(at: 10.95))
        #expect(!focus.isActive(at: 60))
    }

    @Test("Uma revelação nova substitui a anterior, e encerrar o foco velho não apaga o novo")
    func newerRevealReplacesTheOlder() throws {
        let spotlight = RevealSpotlight()
        let first = UUID()
        let second = UUID()
        spotlight.start(target: first, frame: frame, reduceMotion: false, now: 1)
        let oldSerial = try #require(spotlight.focus?.serial)
        spotlight.start(target: second, frame: frame.offsetBy(dx: 50, dy: 0), reduceMotion: false, now: 1.2)

        let newer = try #require(spotlight.focus)
        #expect(newer.target == second && newer.serial != oldSerial)
        spotlight.finish(oldSerial)
        #expect(spotlight.focus == newer)
        spotlight.finish(newer.serial)
        #expect(spotlight.focus == nil)
    }

    @Test("Com Reduzir Movimento não há foco, nem o de antes continua")
    func reduceMotionDoesNotAnimate() {
        let spotlight = RevealSpotlight()
        spotlight.start(target: UUID(), frame: frame, reduceMotion: false, now: 1)
        #expect(spotlight.focus != nil)
        spotlight.start(target: UUID(), frame: frame, reduceMotion: true, now: 1.1)
        #expect(spotlight.focus == nil)
    }

    @Test("Quadro vazio não gera foco")
    func emptyFrameIsIgnored() {
        let spotlight = RevealSpotlight()
        spotlight.start(target: UUID(), frame: .zero, reduceMotion: false, now: 1)
        #expect(spotlight.focus == nil)
    }

    @Test("O foco termina sozinho depois da animação")
    func endsByItself() async throws {
        let spotlight = RevealSpotlight()
        spotlight.start(target: UUID(), frame: frame, reduceMotion: false)
        #expect(spotlight.focus != nil)
        // Espera pela condição, com folga: na suíte inteira os testes disputam o ator principal, e um prazo justo falhava só por carga.
        let deadline = ContinuousClock.now + .seconds(10)
        while spotlight.focus != nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(spotlight.focus == nil)
    }

    // MARK: Conta do quadro

    /// Uma janela de 1 240 × 800 com a lista de murais à esquerda (241) e a barra em cima (52), como a medida de 07/11: área útil de
    /// 999 × 748, rolável em 20 000 pt.
    private var metrics: CanvasScrollMetrics {
        CanvasScrollMetrics(
            contentOffset: .zero, containerSize: CGSize(width: 999, height: 748),
            contentSize: CGSize(width: 20_000, height: 20_000),
            contentInsets: EdgeInsets(top: 52, leading: 241, bottom: 0, trailing: 0))
    }

    @Test("Depois de centralizar, o quadro do alvo fica no meio da área útil, em pontos da área inteira, com qualquer zoom")
    func frameLandsInTheMiddleOfTheUsableArea() throws {
        let origin = CanvasZoom.origin
        let logical = CGRect(x: 1_000, y: 700, width: 220, height: 140)
        for zoom in [CGFloat(1), 0.5, 2] {
            let target = CanvasWorkspaceMath.targetOffset(
                centering: CGPoint(x: logical.midX, y: logical.midY), zoom: zoom, origin: origin, in: metrics)
            let frame = try #require(
                SearchReveal.spotlightFrame(
                    of: logical, in: metrics.scrolled(to: target), zoom: zoom, origin: origin))
            // O meio da área útil, na área inteira: recuo + metade do tamanho útil.
            #expect(abs(frame.midX - (241 + 999 / 2)) < 0.001)
            #expect(abs(frame.midY - (52 + 748 / 2)) < 0.001)
            #expect(abs(frame.width - 220 * zoom) < 0.001 && abs(frame.height - 140 * zoom) < 0.001)
        }
    }

    @Test("Alvo fora da área, ou rolagem ainda sem medida, não dá quadro")
    func offscreenGivesNoFrame() {
        let origin = CanvasZoom.origin
        let far = CGRect(x: 9_000, y: 9_000, width: 200, height: 100)
        #expect(SearchReveal.spotlightFrame(of: far, in: metrics, zoom: 1, origin: origin) == nil)
        let unmeasured = CanvasScrollMetrics(contentOffset: .zero, containerSize: .zero, contentSize: .zero)
        #expect(SearchReveal.spotlightFrame(of: far, in: unmeasured, zoom: 1, origin: origin) == nil)
    }
}
