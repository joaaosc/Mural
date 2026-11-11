import SwiftUI
import Testing

@testable import Mural

/// O véu de quando uma pasta está em foco: o mesmo pixel do filtro de esmaecer de cada cartão, sem pintar onde não há cartão.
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
            FolderFocusVeil(focus: focus(veiled: true), isCovered: false, paperLight: PaperLightActivity())
        }
    }

    @Test(
        "Sobre um cartão opaco, o véu dá a cor do filtro de esmaecer",
        arguments: [Color(red: 0.2, green: 0.4, blue: 0.6), Color(red: 1, green: 0.93, blue: 0.62), .black])
    func veilMatchesTheFilterOnOpaqueCards(color: Color) throws {
        let filtered = try RenderedPixel.read(
            color.cardEmphasis(FolderFocusVeil.emphasis, usesShader: true), size: Self.size, at: Self.center)
        let veiled = try RenderedPixel.read(veiled(color), size: Self.size, at: Self.center)
        #expect(abs(filtered.red - veiled.red) < 0.02, "filtro \(filtered), véu \(veiled)")
        #expect(abs(filtered.green - veiled.green) < 0.02, "filtro \(filtered), véu \(veiled)")
        #expect(abs(filtered.blue - veiled.blue) < 0.02, "filtro \(filtered), véu \(veiled)")
        #expect(veiled.alpha == 1)
    }

    @Test("Onde não há cartão, o véu não pinta nada: o fundo do mural fica como está")
    func veilLeavesEmptyPixelsAlone() throws {
        let pixel = try RenderedPixel.read(veiled(Color.clear), size: Self.size, at: Self.center)
        #expect(pixel.alpha < 0.01, "o véu pintou o vazio: \(pixel)")
    }

    @Test("Sobre um pixel meio transparente (sombra, borda do texto), o véu mantém a opacidade, como o filtro")
    func veilKeepsTheAlphaOfTranslucentPixels() throws {
        let shadow = Color(red: 0.1, green: 0.1, blue: 0.1).opacity(0.4)
        let filtered = try RenderedPixel.read(
            shadow.cardEmphasis(FolderFocusVeil.emphasis, usesShader: true), size: Self.size, at: Self.center)
        let veiled = try RenderedPixel.read(veiled(shadow), size: Self.size, at: Self.center)
        #expect(abs(filtered.alpha - veiled.alpha) < 0.02, "filtro \(filtered), véu \(veiled)")
        #expect(abs(filtered.red - veiled.red) < 0.02, "filtro \(filtered), véu \(veiled)")
    }

    @Test("Sem pasta em foco o véu não muda pixel nenhum")
    func hiddenVeilChangesNothing() throws {
        let color = Color(red: 0.2, green: 0.4, blue: 0.6)
        let pixel = try RenderedPixel.read(
            ZStack {
                color
                FolderFocusVeil(focus: focus(veiled: false), isCovered: false, paperLight: PaperLightActivity())
            }, size: Self.size, at: Self.center)
        #expect(abs(pixel.red - 0.2) < 0.02 && abs(pixel.green - 0.4) < 0.02 && abs(pixel.blue - 0.6) < 0.02, "\(pixel)")
    }

    @Test("Uma pasta em foco pausa a luz de fundo do papel")
    func focusedFolderPausesThePaperLight() {
        let activity = PaperLightActivity()
        #expect(!activity.isBusy)
        activity.isFocusingFolder = true
        #expect(activity.isBusy)
    }
}
