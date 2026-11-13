import AppKit
import SwiftUI
import Testing

@testable import Mural

/// A prévia de vídeo ao passar o ponteiro é uma view do AppKit (`HoverVideoSurface`). Quando o SwiftUI achata um trecho da
/// árvore numa imagem (um filtro Metal, por exemplo), ele não consegue pôr a view do AppKit ali dentro: ela sai da janela e no
/// lugar aparece um quadro amarelo com um círculo vermelho de proibido. Estes testes usam uma camada vermelha chapada no papel
/// do vídeo, numa janela atrás das outras, e conferem se ela continua na janela e desenhada.
@Suite("Cartão de vídeo e views do AppKit")
@MainActor
struct VideoCardAppKitTests {
    private static let side: CGFloat = 40
    private static let canvas: CGFloat = 80

    @Test("O filtro dos momentos, mesmo desligado, tira a view do AppKit da janela: por isso o vídeo do mural fica sem ele")
    func momentFilterEvenDisabledDropsTheAppKitView() async throws {
        let moment = CardMomentEffect(moments: nil, id: UUID(), size: CGSize(width: Self.side, height: Self.side), isEnabled: false)
        let probe = try await Self.probe { surface in surface.frame(width: Self.side, height: Self.side).modifier(moment) }
        #expect(!probe.isInWindow, "o SwiftUI passou a pôr a view do AppKit sob o filtro: o vídeo poderia voltar a tê-lo")
    }

    @Test("O cartão de vídeo como o mural o monta mantém a view do AppKit na janela, com ou sem pasta em foco", arguments: [false, true])
    func boardVideoCardKeepsTheAppKitView(veiled: Bool) async throws {
        let focus = FolderFocus()
        if veiled { focus.show(UUID()) }
        let probe = try await Self.probe { surface in
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    // A mesma sequência de `BoardCanvasView` para um vídeo: esmaecer por cobertura, encolher sem distorção,
                    // escala, opacidade, posição e camada.
                    surface
                        .frame(width: Self.side, height: Self.side)
                        .cardEmphasis(1, usesShader: false)
                        .modifier(
                            FolderHoverShrink(
                                progress: 0, anchor: .zero, minScale: 0.5, size: CGSize(width: Self.side, height: Self.side),
                                reduceMotion: false, allowsDistortion: false)
                        )
                        .scaleEffect(1)
                        .opacity(1)
                        .offset(CGSize(width: (Self.canvas - Self.side) / 2, height: (Self.canvas - Self.side) / 2))
                        .zIndex(1)
                    FolderFocusVeil(focus: focus, isCovered: true, paperLight: PaperLightActivity())
                        .zIndex(BoardFocus.veilLayer)
                }
                .frame(width: Self.canvas, height: Self.canvas, alignment: .topLeading)
                .scaleEffect(1, anchor: .topLeading)
            }
        }
        #expect(probe.isInWindow, "a view do AppKit saiu da janela: o SwiftUI pôs o quadro amarelo no lugar")
        // Sem pasta em foco nada cobre o vídeo: o meio sai vermelho, sem o amarelo do espaço reservado.
        if !veiled { #expect(probe.green < 0.1, "verde médio \(probe.green): o vídeo não saiu desenhado") }
    }

    /// Monta `wrap(camada vermelha de 40 pt)` numa janela fora do caminho, deixa desenhar e devolve se a camada está na janela e o verde
    /// médio do quadrado do meio (0 no vermelho chapado; alto no amarelo do espaço reservado).
    private static func probe<Content: View>(_ wrap: (RedSurface) -> Content) async throws -> (isInWindow: Bool, green: Double) {
        let log = SurfaceLog()
        let content = wrap(RedSurface(log: log)).frame(width: canvas, height: canvas)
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
        for _ in 0..<8 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }
        let view = try #require(log.views.last, "a camada do AppKit nem foi criada")
        return (view.window != nil, try centerGreen(of: host))
    }

    /// Verde médio do quadrado do meio, desenhado pela árvore de camadas.
    private static func centerGreen(of view: NSView) throws -> Double {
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
        let range = Int((canvas - side) / 2) + 2..<Int((canvas + side) / 2) - 2
        let greens = range.flatMap { y in range.map { x in Double(bytes[(y * size + x) * 4 + 1]) / 255 } }
        return greens.reduce(0, +) / Double(greens.count)
    }

    private final class SurfaceLog {
        var views: [NSView] = []
    }

    /// Uma camada vermelha chapada, no papel da camada do vídeo.
    private struct RedSurface: NSViewRepresentable {
        let log: SurfaceLog

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).cgColor
            log.views.append(view)
            return view
        }

        func updateNSView(_ view: NSView, context: Context) {}
    }
}
