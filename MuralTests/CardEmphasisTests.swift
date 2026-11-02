import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// Esmaecer um cartão não pode deixar ver o que está atrás dele.
@MainActor
struct CardEmphasisTests {
    @Test("Cartão esmaecido esconde o cartão que está atrás dele")
    func dimmedCardHidesCardBehind() throws {
        let pixel = try Self.centerPixel(
            ZStack {
                Color.red
                Color.gray.cardEmphasis(0.3, usesShader: true)
            })
        #expect(pixel.isNeutral, "o vermelho de trás atravessou o cartão: \(pixel)")
    }

    @Test("Pasta esmaecida esconde a mídia guardada atrás da própria folha")
    func dimmedFolderHidesItsOwnMedia() throws {
        let pixel = try Self.centerPixel(
            ZStack {
                Color.red
                Color.gray
            }
            .cardEmphasis(0.3, usesShader: true))
        #expect(pixel.isNeutral, "a mídia de trás atravessou a folha: \(pixel)")
    }

    @Test("Controle: a opacidade comum deixaria o cartão de trás aparecer")
    func plainOpacityLetsCardBehindShow() throws {
        let pixel = try Self.centerPixel(
            ZStack {
                Color.red
                Color.gray.opacity(0.3)
            })
        #expect(!pixel.isNeutral, "a leitura do pixel deveria notar o vermelho: \(pixel)")
    }

    @Test("Destaque total deixa o cartão como está")
    func fullEmphasisKeepsCard() throws {
        let pixel = try Self.centerPixel(Color(red: 0.2, green: 0.4, blue: 0.6).cardEmphasis(1, usesShader: true))
        #expect(abs(pixel.red - 0.2) < 0.02)
        #expect(abs(pixel.green - 0.4) < 0.02)
        #expect(abs(pixel.blue - 0.6) < 0.02)
        #expect(pixel.alpha == 1)
    }

    @Test("Esmaecimento alcança todo o conteúdo que ultrapassa o quadro do cartão", arguments: [ColorScheme.light, .dark])
    func dimsContentOutsideLayoutBounds(scheme: ColorScheme) throws {
        let content = Color.gray
            .frame(width: 40, height: 40)
            .overlay { Color.gray.frame(width: 140, height: 600) }
            .cardEmphasis(0.3, usesShader: true)
            .frame(width: 200, height: 700)
            .environment(\.colorScheme, scheme)
        let center = try RenderedPixel.read(content, size: CGSize(width: 200, height: 700), at: CGPoint(x: 100, y: 350))
        for point in [CGPoint(x: 160, y: 350), CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 600)] {
            let overflow = try RenderedPixel.read(content, size: CGSize(width: 200, height: 700), at: point)
            #expect(abs(overflow.red - center.red) < 0.02, "esmaecimento desigual em \(point): \(overflow), centro \(center)")
            #expect(abs(overflow.green - center.green) < 0.02)
            #expect(abs(overflow.blue - center.blue) < 0.02)
            #expect(overflow.alpha == 1)
        }
    }

    @Test("Esmaecimento mantém transparentes os espaços vazios em volta do cartão")
    func dimmingDoesNotPaintOutsideContent() throws {
        let pixel = try RenderedPixel.read(
            Circle().fill(.gray).frame(width: 40, height: 40).cardEmphasis(0.3, usesShader: true).padding(30),
            size: CGSize(width: 100, height: 100), at: CGPoint(x: 10, y: 10))
        #expect(pixel.alpha == 0)
    }

    @Test("O leque e a folha da pasta recebem o mesmo esmaecimento", arguments: [ColorScheme.light, .dark])
    func dimsTheEntireFolderFan(scheme: ColorScheme) throws {
        let peeks = (0..<3).map { index in
            FolderPeekItem(id: UUID(), kind: .sticky, title: "Nota \(index)", fileURL: nil, stickyColor: .pink)
        }
        let folder = FolderCard(folder: BoardItem(kind: .folder, title: "Pasta"), itemCount: 3, peeks: peeks)
            .frame(width: 150, height: 190)
            .cardEmphasis(0, usesShader: true)
            .padding(80)
            .environment(\.colorScheme, scheme)
        let expected = try Self.centerPixel(Theme.canvas.environment(\.colorScheme, scheme))
        for point in [CGPoint(x: 155, y: 175), CGPoint(x: 260, y: 175)] {
            let pixel = try RenderedPixel.read(folder, size: CGSize(width: 310, height: 350), at: point)
            #expect(abs(pixel.red - expected.red) < 0.02, "folha ou leque fora do efeito em \(point): \(pixel)")
            #expect(abs(pixel.green - expected.green) < 0.02)
            #expect(abs(pixel.blue - expected.blue) < 0.02)
            #expect(pixel.alpha == 1)
        }
    }

    @Test("Só o vídeo dispensa o shader: a camada nativa do player não desenha sob um filtro")
    func onlyVideoSkipsShader() {
        for kind in ItemKind.allCases {
            #expect(CardEmphasisEffect.usesShader(for: kind) == (kind != .video), "\(kind)")
        }
    }

    @Test("Sem o shader, a cobertura esmaece o cartão opaco como o shader", arguments: [0.3, 0.7])
    func overlayDimsLikeShader(emphasis: Double) throws {
        let color = Color(red: 0.2, green: 0.4, blue: 0.6)
        let shaded = try Self.centerPixel(color.cardEmphasis(emphasis, usesShader: true))
        let covered = try Self.centerPixel(color.cardEmphasis(emphasis, usesShader: false))
        #expect(abs(shaded.red - covered.red) < 0.02, "shader \(shaded), cobertura \(covered)")
        #expect(abs(shaded.green - covered.green) < 0.02)
        #expect(abs(shaded.blue - covered.blue) < 0.02)
        #expect(covered.alpha == 1)
    }

    @Test("Sem o shader e em destaque total, a cobertura não muda o cartão")
    func overlayKeepsCardAtFullEmphasis() throws {
        let pixel = try Self.centerPixel(Color(red: 0.2, green: 0.4, blue: 0.6).cardEmphasis(1, usesShader: false))
        #expect(abs(pixel.red - 0.2) < 0.02)
        #expect(abs(pixel.green - 0.4) < 0.02)
        #expect(abs(pixel.blue - 0.6) < 0.02)
    }

    @Test("O ambiente diz esmaecido só abaixo de 1", arguments: [(0.3, true), (0.999, true), (1.0, false)])
    func environmentIsDimmedOnlyBelowOne(emphasis: Double, dimmed: Bool) throws {
        #expect(CardEmphasisEffect.isDimmed(emphasis) == dimmed)
        // O leitor do ambiente pinta de vermelho quando esmaecido e de azul quando não; a mistura com o mural (neutro) não
        // inverte qual dos dois canais é maior.
        let pixel = try Self.centerPixel(DimmedProbe().cardEmphasis(emphasis, usesShader: true))
        #expect((pixel.red > pixel.blue) == dimmed, "\(pixel)")
    }

    @Test("Voltar ao destaque não recria o cartão: o estado e as tarefas dele continuam", arguments: [true, false])
    func returningToFullEmphasisKeepsTheCard(usesShader: Bool) async throws {
        let state = EmphasisState()
        let log = AppearanceLog()
        let host = NSHostingView(rootView: EmphasisHost(state: state, usesShader: usesShader, log: log))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 60, height: 60), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        try await settle(host)
        #expect(log.tokens.count == 1, "o cartão deveria aparecer uma vez: \(log.tokens)")

        // O último quadro da volta ao destaque: de esmaecido para 1.
        state.emphasis = 1
        try await settle(host)
        #expect(log.dimmedValues.contains(false), "a sonda não viu o quadro de destaque 1: \(log.dimmedValues)")
        state.emphasis = 0.3
        try await settle(host)
        #expect(log.tokens.count == 1, "o cartão foi recriado ao cruzar o destaque 1: \(log.tokens)")
    }

    private func settle(_ host: NSView) async throws {
        for _ in 0..<5 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Observable
    final class EmphasisState {
        var emphasis = 0.3
    }

    /// Guarda o identificador de cada aparição do cartão: um cartão recriado aparece de novo, com estado novo.
    private final class AppearanceLog {
        var tokens: [UUID] = []
        /// Cada valor de `cardIsDimmed` que a sonda viu, na ordem: prova que a volta ao destaque 1 chegou à árvore.
        var dimmedValues: [Bool] = []
    }

    private struct IdentityProbe: View {
        let log: AppearanceLog
        @Environment(\.cardIsDimmed) private var isDimmed
        @State private var token = UUID()
        var body: some View {
            Color.gray.frame(width: 40, height: 40)
                .onAppear { log.tokens.append(token) }
                .onChange(of: isDimmed, initial: true) { _, dimmed in log.dimmedValues.append(dimmed) }
        }
    }

    /// Lê o destaque do modelo observável dentro da árvore, como o mural faz com o foco.
    private struct EmphasisHost: View {
        let state: EmphasisState
        let usesShader: Bool
        let log: AppearanceLog
        var body: some View {
            IdentityProbe(log: log).cardEmphasis(state.emphasis, usesShader: usesShader)
        }
    }

    private struct DimmedProbe: View {
        @Environment(\.cardIsDimmed) private var isDimmed
        var body: some View { isDimmed ? Color.red : Color.blue }
    }

    private static func centerPixel(_ content: some View) throws -> RenderedPixel {
        try RenderedPixel.read(content, size: CGSize(width: 40, height: 40), at: CGPoint(x: 20, y: 20))
    }
}
