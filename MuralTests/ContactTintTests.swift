import Foundation
import Testing

@testable import Mural

@Suite("Cor do contato pelo nome")
struct ContactTintTests {
    @Test("O mesmo nome dá sempre a mesma cor, em qualquer execução")
    func stableAcrossRuns() {
        // Valores fixos da conta FNV-1a: se mudarem, os contatos já no mural trocam de cor.
        #expect(ContactTint(name: "Beatriz Almeida").index == 11)
        #expect(ContactTint(name: "Ana").index == 5)
    }

    @Test("Maiúsculas, acentos e espaços nas pontas não mudam a cor")
    func ignoresCaseAccentsAndPadding() {
        #expect(ContactTint(name: "José Ribeiro") == ContactTint(name: "  jose ribeiro "))
        #expect(ContactTint(name: "ANA") == ContactTint(name: "ana"))
    }

    @Test("Nomes diferentes se espalham pelos matizes")
    func spreads() {
        let names = ["Ana", "Bruno", "Carla", "Diego", "Elisa", "Fábio", "Gabi", "Hugo", "Iara", "João", "Karina", "Lúcio", "Marta"]
        #expect(Set(names.map { ContactTint(name: $0).index }).count >= 6)
    }

    @Test("O branco do monograma tem contraste de texto grande em todos os matizes, no claro e no escuro")
    func monogramContrast() {
        for index in ContactTint.hues.indices {
            let tint = ContactTint(index: index)
            for dark in [false, true] {
                let colors = tint.monogram(dark: dark)
                #expect(colors.top.contrast(with: .white) >= 3.0, "matiz \(index), escuro: \(dark), topo")
                #expect(colors.bottom.contrast(with: .white) >= 3.0, "matiz \(index), escuro: \(dark), base")
            }
        }
    }

    @Test("Os ícones coloridos têm contraste de 4,5 com o papel do modo")
    func accentContrast() {
        for index in ContactTint.hues.indices {
            let tint = ContactTint(index: index)
            #expect(tint.accent(dark: false).contrast(with: .lightPaper) >= 4.5, "matiz \(index), claro")
            #expect(tint.accent(dark: true).contrast(with: .darkPaper) >= 4.5, "matiz \(index), escuro")
        }
    }

    @Test("HSB vira RGB nos pontos conhecidos")
    func hsbConversion() {
        let red = ContactTint.RGB(hue: 0, saturation: 1, brightness: 1)
        #expect(red == ContactTint.RGB(red: 1, green: 0, blue: 0))
        let gray = ContactTint.RGB(hue: 0.5, saturation: 0, brightness: 0.5)
        #expect(gray == ContactTint.RGB(red: 0.5, green: 0.5, blue: 0.5))
        let blue = ContactTint.RGB(hue: 2.0 / 3.0, saturation: 1, brightness: 1)
        #expect(abs(blue.blue - 1) < 1e-9 && blue.red < 1e-9)
    }
}
