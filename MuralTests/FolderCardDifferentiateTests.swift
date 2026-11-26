import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// A pasta colorida mostra a cor só pela tinta; com "Diferenciar sem cor" ligado ela ganha a bolinha com o símbolo da cor.
@Suite("Pasta colorida com Diferenciar sem cor")
@MainActor
struct FolderCardDifferentiateTests {
    private func render(tag: TagColor?, differentiate: Bool) throws -> Data {
        let folder = BoardItem(kind: .folder, title: "Viagem", colorTag: tag)
        let card = FolderCard(folder: folder, itemCount: 0, peeks: [])
            .frame(width: 200, height: 150)
            .environment(\._accessibilityDifferentiateWithoutColor, differentiate)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        return try #require(NSBitmapImageRep(cgImage: image).tiffRepresentation)
    }

    @Test("Com a opção ligada a pasta colorida desenha a bolinha; desligada, não muda nada")
    func coloredFolderGetsTheDot() throws {
        // A primeira renderização do processo prepara fontes e caches e pode sair alguns pixels diferente: descartada.
        _ = try render(tag: .red, differentiate: false)
        let plain = try render(tag: .red, differentiate: false)
        let differentiated = try render(tag: .red, differentiate: true)
        #expect(plain != differentiated, "ligar \"Diferenciar sem cor\" muda o desenho da pasta colorida")
    }

    @Test("Pasta sem cor não ganha bolinha com a opção ligada")
    func uncoloredFolderStaysTheSame() throws {
        // A primeira renderização do processo prepara fontes e caches e pode sair alguns pixels diferente: descartada.
        _ = try render(tag: nil, differentiate: false)
        let plain = try render(tag: nil, differentiate: false)
        let differentiated = try render(tag: nil, differentiate: true)
        #expect(plain == differentiated)
    }
}

/// A fileira de cores da folha de pasta: com "Diferenciar sem cor" cada cor leva o símbolo dela.
@Suite("Folha de pasta com Diferenciar sem cor")
@MainActor
struct FolderEditorDifferentiateTests {
    private func render(differentiate: Bool) throws -> Data {
        let sheet = FolderEditorSheet(title: "Nova pasta", actionTitle: "Criar", onCancel: {}, onConfirm: { _, _, _ in })
            .environment(\._accessibilityDifferentiateWithoutColor, differentiate)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        return try #require(NSBitmapImageRep(cgImage: image).tiffRepresentation)
    }

    @Test("Com a opção ligada a fileira de cores desenha os símbolos")
    func colorRowGetsSymbols() throws {
        // A primeira renderização do processo prepara fontes e caches e pode sair alguns pixels diferente: descartada.
        _ = try render(differentiate: false)
        let plain = try render(differentiate: false)
        let differentiated = try render(differentiate: true)
        #expect(plain != differentiated)
    }
}
