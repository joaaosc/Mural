import CoreGraphics
import Foundation
import SwiftUI
import Testing

@testable import Mural

/// As ondas de luz do mural: o estado (onde, quando começa e termina, qual substitui qual) e as contas de onde nascem.
@Suite("Ondas de luz do mural")
@MainActor
struct LightWavesTests {
    @Test("Uma onda vale por 0,5 s mais a folga e depois não toca mais; a de fechar anda para dentro")
    func startKeepsTheCenterAndTheWindow() throws {
        let waves = LightWaves()
        waves.start(.folderOpen, at: CGPoint(x: 300, y: 200), now: 10)
        let wave = try #require(waves.current)
        #expect(wave.center == CGPoint(x: 300, y: 200) && wave.kind == .folderOpen && !wave.isInward)
        #expect(wave.isActive(at: 10) && wave.isActive(at: 10.7))
        #expect(!wave.isActive(at: 10.85) && !wave.isActive(at: 60))
        #expect(LightWaves.duration <= 0.5)

        waves.start(.folderClose, at: .zero, now: 20)
        #expect(waves.current?.isInward == true)
    }

    @Test("Uma onda nova substitui a anterior, e encerrar a velha não apaga a nova")
    func newerWaveReplacesTheOlder() throws {
        let waves = LightWaves()
        waves.start(.folderClose, at: .zero, now: 1)
        let first = try #require(waves.current)
        waves.start(.folderOpen, at: CGPoint(x: 5, y: 5), now: 1.1)
        let second = try #require(waves.current)
        #expect(second.serial != first.serial && second.kind == .folderOpen)

        waves.finish(first.serial)
        #expect(waves.current == second)
        waves.finish(second.serial)
        #expect(waves.current == nil)
    }

    @Test("A onda termina sozinha, um pouco depois do fim da animação")
    func endsByItself() async throws {
        let waves = LightWaves()
        waves.start(.folderOpen, at: .zero)
        #expect(waves.current != nil)
        let deadline = ContinuousClock.now + .seconds(10)
        while waves.current != nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(waves.current == nil)
    }

    @Test("Só a pasta do mural livre abre ou fecha com onda: entre níveis de dentro de pastas e cartões, nenhuma")
    func folderTransitions() {
        let folder = UUID()
        let inner = UUID()
        let note = UUID()
        let opened = LightWaves.folderTransition(from: [], to: [.collection(folder)])
        #expect(opened?.kind == .folderOpen && opened?.folderID == folder)
        let closed = LightWaves.folderTransition(from: [.collection(folder)], to: [])
        #expect(closed?.kind == .folderClose && closed?.folderID == folder)

        #expect(LightWaves.folderTransition(from: [.collection(folder)], to: [.collection(folder), .collection(inner)]) == nil)
        #expect(LightWaves.folderTransition(from: [.collection(folder), .collection(inner)], to: [.collection(folder)]) == nil)
        #expect(LightWaves.folderTransition(from: [], to: [.item(note)]) == nil)
        #expect(LightWaves.folderTransition(from: [.item(note)], to: []) == nil)
        #expect(LightWaves.folderTransition(from: [.collection(folder)], to: [.collection(folder)]) == nil)
        // Do mural a uma pasta dentro de pasta (busca que abre direto no fundo): não é o cartão do mural que abre.
        #expect(LightWaves.folderTransition(from: [], to: [.collection(folder), .collection(inner)]) == nil)
    }

    /// A janela de 1 240 × 800 com a lista de murais à esquerda (241) e a barra em cima (52) das medidas de 07/11.
    private var metrics: CanvasScrollMetrics {
        CanvasScrollMetrics(
            contentOffset: .zero, containerSize: CGSize(width: 999, height: 748),
            contentSize: CGSize(width: 20_000, height: 20_000),
            contentInsets: EdgeInsets(top: 52, leading: 241, bottom: 0, trailing: 0))
    }

    @Test("O centro da onda é o centro do quadro na janela inteira, com qualquer zoom; fora da área não há onda")
    func centerIsTheFrameCenterOnScreen() throws {
        let origin = CanvasZoom.origin
        let logical = CGRect(x: 1_000, y: 700, width: 220, height: 140)
        for zoom in [CGFloat(1), 0.5, 2] {
            let target = CanvasWorkspaceMath.targetOffset(
                centering: CGPoint(x: logical.midX, y: logical.midY), zoom: zoom, origin: origin, in: metrics)
            let center = try #require(LightWaves.center(of: logical, in: metrics.scrolled(to: target), zoom: zoom, origin: origin))
            #expect(abs(center.x - (241 + 999 / 2)) < 0.001)
            #expect(abs(center.y - (52 + 748 / 2)) < 0.001)
        }
        let far = CGRect(x: 9_000, y: 9_000, width: 200, height: 100)
        #expect(LightWaves.center(of: far, in: metrics, zoom: 1, origin: origin) == nil)
    }
}
