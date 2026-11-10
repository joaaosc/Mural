import Foundation
import Testing

@testable import MuralKit

/// Um mural que não usa nada novo grava os MESMOS bytes de antes. O texto abaixo é o `board.json` como uma build anterior o gravou
/// (chaves em ordem, datas como número): a build atual o lê e o regrava idêntico, e a versão do formato não se mexe. O teste passa
/// igual no código de antes e no de agora; é isso que ele prova.
@Suite("Bytes de murais antigos")
struct BoardBytesStabilityTests {
    private static let legacy = Data(
        #"""
        {"formatVersion":16,"items":[{"createdAt":700000000,"fileName":"AAAAAAAA-0000-4000-8000-000000000004.pdf","id":"11111111-1111-4111-8111-111111111111","kind":"pdf","position":{"x":120,"y":80.5},"title":"Relatório"},{"createdAt":700000001,"id":"22222222-2222-4222-8222-222222222222","kind":"text","position":{"x":300,"y":80},"tags":["Viagem"],"text":"Nota","title":"Nota"},{"colorTag":"red","createdAt":700000002,"id":"33333333-3333-4333-8333-333333333333","kind":"sticky","position":{"x":500,"y":80},"stickyColor":"yellow","text":"Post-it","title":"Post-it"}]}
        """#.utf8)

    @Test("O mural sem destaque e sem livro é lido e regravado byte a byte, na mesma versão")
    func legacyBoardKeepsItsBytes() throws {
        let board = try JSONDecoder().decode(Board.self, from: Self.legacy)
        #expect(board.formatVersion == 16)
        #expect(board.requiredFormatVersion == 16, "a versão exigida não sobe sem recurso novo")

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(try encoder.encode(board) == Self.legacy)
    }
}
