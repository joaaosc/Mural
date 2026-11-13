import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// O véu de quando uma pasta está em foco: o mesmo pixel do filtro de esmaecer de cada cartão, e o fundo do mural esmaecido junto.
@Suite("Véu da pasta em foco")
@MainActor
struct FolderFocusVeilTests {
    private static let size = CGSize(width: 40, height: 40)
    private static let center = CGPoint(x: 20, y: 20)

    /// Um foco com uma pasta qualquer: o véu só olha se há pasta em foco.
    private func focus(veiled: Bool) -> FolderFocus {
        let focus = FolderFocus()
        focus.show(veiled ? UUID() : nil)
        return focus
    }

    private func veiled(_ content: some View) -> some View {
        ZStack {
            content
            FolderFocusVeil(focus: focus(veiled: true), isCovered: false)
        }
    }

    @Test(
        "Sobre um cartão opaco, o véu dá a cor do filtro de esmaecer",
        arguments: [Color(red: 0.2, green: 0.4, blue: 0.6), Color(red: 1, green: 0.93, blue: 0.62), .black])
    func veilMatchesTheFilterOnOpaqueCards(color: Color) throws {
        let filtered = try RenderedPixel.read(
            color.cardEmphasis(FolderFocusVeil.emphasis, kind: .image), size: Self.size, at: Self.center)
        let veiled = try RenderedPixel.read(veiled(color), size: Self.size, at: Self.center)
        #expect(abs(filtered.red - veiled.red) < 0.02, "filtro \(filtered), véu \(veiled)")
        #expect(abs(filtered.green - veiled.green) < 0.02, "filtro \(filtered), véu \(veiled)")
        #expect(abs(filtered.blue - veiled.blue) < 0.02, "filtro \(filtered), véu \(veiled)")
        #expect(veiled.alpha == 1)
    }

    @Test("Onde não há cartão, o véu pinta a cor do mural na mesma medida: o fundo esmaece junto, por igual")
    func veilCoversTheBackgroundEvenly() throws {
        let pixel = try RenderedPixel.read(veiled(Color.clear), size: Self.size, at: Self.center)
        #expect(abs(pixel.alpha - (1 - FolderFocusVeil.emphasis)) < 0.02, "o véu deveria cobrir o vazio: \(pixel)")
    }

    @Test("Sem pasta em foco o véu não muda pixel nenhum")
    func hiddenVeilChangesNothing() throws {
        let color = Color(red: 0.2, green: 0.4, blue: 0.6)
        let pixel = try RenderedPixel.read(
            ZStack {
                color
                FolderFocusVeil(focus: focus(veiled: false), isCovered: false)
            }, size: Self.size, at: Self.center)
        #expect(abs(pixel.red - 0.2) < 0.02 && abs(pixel.green - 0.4) < 0.02 && abs(pixel.blue - 0.6) < 0.02, "\(pixel)")
    }
}
