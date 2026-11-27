import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// A nota tingida mostra a cor só pela tinta; com "Diferenciar sem cor" ligado ela ganha a bolinha com o símbolo da cor.
@Suite("Nota tingida com Diferenciar sem cor")
@MainActor
struct PaperCardDifferentiateTests {
    private func render(tint: TagColor?, differentiate: Bool) throws -> Data {
        let card = PaperCard(title: "Nota", tint: tint, preview: { _ in nil })
            .frame(width: 160, height: 120)
            .environment(\._accessibilityDifferentiateWithoutColor, differentiate)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        return try #require(NSBitmapImageRep(cgImage: image).tiffRepresentation)
    }

    @Test("Com a opção ligada a nota tingida desenha a bolinha; desligada, não muda nada")
    func tintedNoteGetsTheDot() throws {
        // A primeira renderização do processo prepara fontes e caches e pode sair alguns pixels diferente: descartada.
        _ = try render(tint: .red, differentiate: false)
        let plain = try render(tint: .red, differentiate: false)
        let differentiated = try render(tint: .red, differentiate: true)
        #expect(plain != differentiated, "ligar \"Diferenciar sem cor\" muda o desenho da nota tingida")
    }

    @Test("Nota sem cor não ganha bolinha com a opção ligada")
    func untintedNoteStaysTheSame() throws {
        // A primeira renderização do processo prepara fontes e caches e pode sair alguns pixels diferente: descartada.
        _ = try render(tint: nil, differentiate: false)
        let plain = try render(tint: nil, differentiate: false)
        let differentiated = try render(tint: nil, differentiate: true)
        #expect(plain == differentiated)
    }
}
