import CoreGraphics
import MuralKit
import Testing

@testable import Mural

@Suite("Cartão de evento: desenho por tamanho")
@MainActor
struct CalendarEventCardLayoutTests {
    @Test("Sem tamanho (pasta, prévia): o desenho médio")
    func withoutShownSize() {
        #expect(CalendarEventCard.layout(for: nil) == .medium)
    }

    @Test(
        "Cada tamanho pronto escolhe o próprio desenho",
        arguments: [
            (CGSize(width: 120, height: 120), CalendarCardSize.small),
            (CGSize(width: 240, height: 120), CalendarCardSize.medium),
            (CGSize(width: 240, height: 240), CalendarCardSize.large),
        ])
    func presets(size: CGSize, expected: CalendarCardSize) {
        #expect(CalendarEventCard.layout(for: size) == expected)
    }

    @Test("Perto de um tamanho pronto vale ele: 238 × 121 é o médio, 130 × 130 o pequeno, 200 × 200 o grande")
    func nearPresets() {
        #expect(CalendarEventCard.layout(for: CGSize(width: 238, height: 121)) == .medium)
        #expect(CalendarEventCard.layout(for: CGSize(width: 130, height: 130)) == .small)
        #expect(CalendarEventCard.layout(for: CGSize(width: 200, height: 200)) == .large)
    }

    @Test("Tamanho inválido (zero, negativo, NaN): o desenho médio")
    func invalidSizes() {
        #expect(CalendarEventCard.layout(for: .zero) == .medium)
        #expect(CalendarEventCard.layout(for: CGSize(width: -120, height: 120)) == .medium)
        #expect(CalendarEventCard.layout(for: CGSize(width: CGFloat.nan, height: 120)) == .medium)
    }
}
