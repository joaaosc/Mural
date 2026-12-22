import Foundation
import Testing

@testable import MuralKit

struct FreeTextAlignmentTests {
    @Test("Esquerda e direita sobem o mural para o formato 21; voltar ao centro devolve a versão e os bytes de antes")
    func alignmentRaisesTheFormatOnlyWhileSet() throws {
        let original = BoardFreeText(
            text: "Anotação", position: BoardPoint(x: 10, y: 20), createdAt: Date(timeIntervalSinceReferenceDate: 0))
        var board = Board(freeTexts: [original])
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let bytesBefore = try encoder.encode(board.freeTexts[0])
        #expect(board.requiredFormatVersion == 7)

        let toLeading = board.setFreeTextAlignment(id: original.id, to: .leading)
        #expect(toLeading)
        #expect(board.freeTexts[0].alignment == .leading)
        #expect(board.formatVersion == Board.freeTextAlignmentFormatVersion)
        let again = board.setFreeTextAlignment(id: original.id, to: .leading)
        #expect(!again, "o mesmo alinhamento não é mudança")
        let missing = board.setFreeTextAlignment(id: UUID(), to: .trailing)
        #expect(!missing, "texto que não existe")

        let toCenter = board.setFreeTextAlignment(id: original.id, to: .center)
        #expect(toCenter)
        #expect(board.freeTexts[0].alignment == nil, "o centro não é guardado")
        #expect(board.formatVersion == 7)
        #expect(try encoder.encode(board.freeTexts[0]) == bytesBefore)
    }

    @Test("Ida e volta pelo arquivo guarda o alinhamento; um nome desconhecido vale centro sem recusar o texto")
    func alignmentDecodesTolerantly() throws {
        let aligned = BoardFreeText(text: "Direita", position: BoardPoint(x: 1, y: 2), alignment: .trailing)
        let data = try JSONEncoder().encode(aligned)
        #expect(try JSONDecoder().decode(BoardFreeText.self, from: data) == aligned)

        let future = try #require(String(data: data, encoding: .utf8)?.replacingOccurrences(of: "\"trailing\"", with: "\"justified\""))
        let decoded = try JSONDecoder().decode(BoardFreeText.self, from: Data(future.utf8))
        #expect(decoded.alignment == nil)
        #expect(decoded.text == "Direita")

        var direct = aligned
        direct.alignment = .center
        var board = Board(freeTexts: [])
        board.add(direct)
        #expect(board.freeTexts[0].alignment == nil, "atribuir o centro direto também não grava a chave")
        #expect(board.requiredFormatVersion == 7)
    }
}
