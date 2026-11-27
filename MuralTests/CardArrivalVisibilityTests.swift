import AppKit
import SwiftUI
import Testing

@testable import Mural

/// A chegada do cartão novo (`CardMomentEffect`) começa em opacidade 0 e só termina visível se o animador tocar. Estes testes
/// montam um quadrado vermelho com o efeito numa janela atrás das outras e leem o pixel do meio depois que tudo assenta: o cartão
/// tem de terminar visível em qualquer ordem entre o primeiro desenho, o `onChange` e o relógio.
@Suite("Chegada do cartão novo termina visível")
@MainActor
struct CardArrivalVisibilityTests {
    private static let side: CGFloat = 40

    @Test("Cartão que nasce junto com a chegada termina opaco")
    func bornWithTheMoment() async throws {
        let moments = CardMoments()
        let id = UUID()
        moments.start(.arrival, for: [id])
        let red = try await Self.settledRed(moments: moments, id: id)
        #expect(red > 0.9, "vermelho \(red): o cartão ficou invisível")
    }

    @Test("Chegada que começa com o cartão já na tela termina opaca")
    func momentAfterMount() async throws {
        let moments = CardMoments()
        let id = UUID()
        let red = try await Self.settledRed(moments: moments, id: id) {
            moments.start(.arrival, for: [id])
        }
        #expect(red > 0.9, "vermelho \(red): o cartão ficou invisível")
    }

    @Test("Com a atualização da tela demorando entre o primeiro desenho e o onChange, a chegada vencida não deixa o cartão invisível")
    func lateOnChangeStillEndsVisible() async throws {
        let moments = CardMoments()
        let id = UUID()
        // A chegada ainda vale por 0,5 s no primeiro desenho do cartão; a mesma atualização da tela leva 0,9 s (fechar uma página,
        // remontar o mural), e o `onChange`, que roda depois dela, já recebe a chegada vencida. As folgas são largas de propósito:
        // com a máquina carregada o primeiro desenho atrasa, e com 30 ms a chegada já nascia vencida e o teste não provava nada.
        let duration = CardMoments.Moment(kind: .arrival, serial: 0, startedAt: 0).duration
        moments.start(.arrival, for: [id], now: ProcessInfo.processInfo.systemUptime - duration - CardMoments.Moment.slack + 0.5)
        let red = try await Self.settledRed(moments: moments, id: id, slowSibling: 0.9)
        #expect(red > 0.9, "vermelho \(red): o cartão ficou preso em opacidade 0 até o mural ser mexido")
    }

    @Test("Cartão que dá lugar à página dele e volta depois da chegada termina opaco")
    func returnsAfterItsPageCloses() async throws {
        let moments = CardMoments()
        let id = UUID()
        let presence = Presence()
        moments.start(.arrival, for: [id])
        // Como o `HeroSlot`: com a página aberta o cartão vira um espaço vazio, e volta ao fechar. A chegada já tocou e venceu.
        let red = try await Self.settledRed(
            moments: moments, id: id, presence: presence,
            steps: [{ presence.isPresented = true }, { presence.isPresented = false }])
        #expect(red > 0.9, "vermelho \(red): o cartão voltou da página em 96 % e invisível")
    }

    @Test("Controle: a leitura enxerga um cartão invisível")
    func probeSeesOpacity() async throws {
        let red = try await Self.settledRed(moments: CardMoments(), id: UUID(), hidden: true)
        #expect(red < 0.1, "vermelho \(red): a leitura não vê a opacidade")
    }

    /// Monta o quadrado com o efeito, roda `change` depois do primeiro desenho, deixa assentar 0,8 s e devolve o vermelho médio do
    /// meio (1 com o cartão opaco, 0 com ele invisível). `slowSibling` é quanto a primeira atualização da tela demora depois do
    /// cartão (uma view vizinha cujo primeiro corpo segura a linha principal). Cada um de `steps` roda depois, com outros 0,8 s.
    private static func settledRed(
        moments: CardMoments, id: UUID, slowSibling: TimeInterval = 0,
        hidden: Bool = false, presence: Presence = Presence(), steps: [() -> Void] = [], change: () -> Void = {}
    ) async throws -> Double {
        let canvas = side * 2
        let content = ZStack {
            PresentableSurface(presence: presence)
                .frame(width: side, height: side)
                .modifier(CardMomentEffect(moments: moments, id: id, isEnabled: true))
                .opacity(hidden ? 0 : 1)
            SlowView(duration: slowSibling, log: SlowLog())
        }
        .frame(width: canvas, height: canvas)
        let host = NSHostingView(rootView: content)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: canvas, height: canvas), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        change()
        for step in [{}] + steps {
            step()
            for _ in 0..<27 {
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(30))
            }
        }
        return try centerRed(of: host, canvas: canvas)
    }

    private static func centerRed(of view: NSView, canvas: CGFloat) throws -> Double {
        let layer = try #require(view.layer)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let size = Int(canvas)
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            layer.render(in: context)
            return true
        }
        try #require(drawn)
        let range = Int((canvas - side) / 2) + 4..<Int((canvas + side) / 2) - 4
        let reds = range.flatMap { y in range.map { x in Double(bytes[(y * size + x) * 4]) / 255 } }
        return reds.reduce(0, +) / Double(reds.count)
    }

    private final class SlowLog {
        var didRun = false
    }

    /// Uma view vazia cujo primeiro corpo segura a linha principal por `duration`.
    private struct SlowView: View {
        let duration: TimeInterval
        let log: SlowLog

        var body: some View {
            if !log.didRun {
                log.didRun = true
                let until = ProcessInfo.processInfo.systemUptime + duration
                while ProcessInfo.processInfo.systemUptime < until {}
            }
            return Color.clear.frame(width: 1, height: 1)
        }
    }

    @Observable
    final class Presence {
        var isPresented = false
    }

    /// O cartão ou, com a página dele aberta, um espaço vazio (dois ramos, como o `HeroSlot`).
    private struct PresentableSurface: View {
        let presence: Presence

        var body: some View {
            if presence.isPresented {
                Color.clear
            } else {
                RedSurface()
            }
        }
    }

    /// Uma camada vermelha chapada, no papel do cartão.
    private struct RedSurface: NSViewRepresentable {
        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).cgColor
            return view
        }

        func updateNSView(_ view: NSView, context: Context) {}
    }
}
