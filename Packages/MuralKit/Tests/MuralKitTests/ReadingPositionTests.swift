import CoreGraphics
import Foundation
import Testing

@testable import MuralKit

@Suite("ReadingPosition: campos opcionais e compatibilidade")
struct ReadingPositionTests {
    private let id = UUID()

    private func roundTrip(_ position: ReadingPosition) throws -> ReadingPosition {
        try JSONDecoder().decode(ReadingPosition.self, from: JSONEncoder().encode(position))
    }

    @Test("PDF com o ajuste automático grava e lê o campo novo")
    func pdfAutoFitRoundTrip() throws {
        let fit = ReadingPosition.pdf(
            itemID: id, pageIndex: 2, scale: 1.4, pointInPage: BoardPoint(x: 1, y: 2), isAutoFit: true)
        let fixed = ReadingPosition.pdf(
            itemID: id, pageIndex: 2, scale: 1.4, pointInPage: BoardPoint(x: 1, y: 2), isAutoFit: false)
        #expect(try roundTrip(fit) == fit)
        #expect(try roundTrip(fixed) == fixed)
        #expect(try roundTrip(fit) != fixed)
    }

    @Test("Posição de PDF sem o campo novo (formato antigo) ainda é lida, com o campo ausente")
    func pdfOldFormatDecodes() throws {
        let current = ReadingPosition.pdf(itemID: id, pageIndex: 1, scale: 1.2, pointInPage: BoardPoint(x: 3, y: 4))
        // Sem `isAutoFit`, a codificação já é a do formato antigo: o campo opcional nem é escrito.
        let data = try JSONEncoder().encode(current)
        #expect(!String(decoding: data, as: UTF8.self).contains("isAutoFit"))
        let decoded = try JSONDecoder().decode(ReadingPosition.self, from: data)
        #expect(decoded == .pdf(itemID: id, pageIndex: 1, scale: 1.2, pointInPage: BoardPoint(x: 3, y: 4), isAutoFit: nil))
    }

    @Test("Posição de nota com fração faz a ida e volta, e a antiga não tem fração")
    func itemFractionRoundTrip() throws {
        let withFraction = ReadingPosition.item(itemID: id, visibleContentY: 300, fraction: 0.25)
        #expect(try roundTrip(withFraction) == withFraction)

        let old = ReadingPosition.item(itemID: id, visibleContentY: 300)
        let data = try JSONEncoder().encode(old)
        #expect(!String(decoding: data, as: UTF8.self).contains("fraction"))
        #expect(try JSONDecoder().decode(ReadingPosition.self, from: data) == old)
    }

    @Test("Com fração, mudar a altura do conteúdo mantém o mesmo trecho no alto")
    func fractionSurvivesHeightChange() {
        let saved = ReadingPosition.itemSnapshot(itemID: id, visibleContentY: 500, contentHeight: 2000)
        #expect(saved == .item(itemID: id, visibleContentY: 500, fraction: 0.25))
        // Coluna mais estreita: o texto ficou mais alto.
        #expect(ReadingPosition.itemTargetY(saved, contentHeight: 3000, viewportHeight: 600) == 750)
        // Sem mudança, volta ao próprio Y.
        #expect(ReadingPosition.itemTargetY(saved, contentHeight: 2000, viewportHeight: 600) == 500)
    }

    @Test("Sem fração (formato antigo), vale o Y absoluto")
    func absoluteYWithoutFraction() {
        let old = ReadingPosition.item(itemID: id, visibleContentY: 500)
        #expect(ReadingPosition.itemTargetY(old, contentHeight: 3000, viewportHeight: 600) == 500)
    }

    @Test("O alvo da fração respeita o limite alcançável")
    func fractionIsClamped() {
        let saved = ReadingPosition.item(itemID: id, visibleContentY: 0, fraction: 1)
        #expect(ReadingPosition.itemTargetY(saved, contentHeight: 1000, viewportHeight: 600) == 400)
    }

    @Test("Altura inválida não grava fração")
    func snapshotWithoutHeight() {
        #expect(
            ReadingPosition.itemSnapshot(itemID: id, visibleContentY: 10, contentHeight: 0)
                == .item(itemID: id, visibleContentY: 10, fraction: nil))
    }

    @Test("PDF antigo conta como ajuste só se a escala salva coincide com a do ajuste (1 %)")
    func autoFitInference() {
        #expect(ReadingPosition.pdfWasAutoFit(isAutoFit: true, savedScale: 3, currentFitScale: 1))
        #expect(!ReadingPosition.pdfWasAutoFit(isAutoFit: false, savedScale: 1, currentFitScale: 1))
        #expect(ReadingPosition.pdfWasAutoFit(isAutoFit: nil, savedScale: 1.005, currentFitScale: 1))
        #expect(!ReadingPosition.pdfWasAutoFit(isAutoFit: nil, savedScale: 1.05, currentFitScale: 1))
        #expect(!ReadingPosition.pdfWasAutoFit(isAutoFit: nil, savedScale: 1, currentFitScale: .nan))
    }
}
