import Foundation
import StretchText
import Testing

@testable import MuralKit

@Suite("Dobra das notas")
struct NoteFoldingTests {
    static let body = "A visita é na segunda. Medir a parede norte.\n\nUma frase só."

    static let firstID = StretchID(path: [0])!

    /// Escolha da segunda frase do primeiro bloco, como se viesse do modelo.
    static func modelRecord(for source: String = body) -> KeySentenceRecord {
        KeySentenceRecord(
            source: source, choices: [0: SentenceChoice(sentenceID: SentenceID(segment: 0, index: 1), source: .model)])
    }

    @Test("Só o corpo da nota e a abertura da lista dobram; post-it, imagem e pasta não")
    func foldableSources() {
        #expect(NoteFolding.source(of: BoardItem(kind: .text, title: "T", text: Self.body)) == Self.body)
        let list = BoardItem(kind: .checklist, title: "L", checklist: ChecklistDocument(title: "L", intro: "Abre. Fecha.", sections: []))
        #expect(NoteFolding.source(of: list) == "Abre. Fecha.")
        #expect(NoteFolding.source(of: BoardItem(kind: .sticky, title: "S", text: Self.body)) == nil)
        #expect(NoteFolding.source(of: BoardItem(kind: .image, title: "I", text: Self.body)) == nil)
        #expect(NoteFolding.source(of: BoardItem(kind: .text, title: "T", text: "  \n ")) == nil)
        #expect(NoteFolding.fold(for: BoardItem(kind: .folder, title: "P")) == nil)
    }

    @Test("Sem escolhas guardadas, dobra pela primeira frase")
    func firstSentenceWithoutRecord() throws {
        let result = NoteFolding.fold(Self.body, record: nil)
        let stretch = try #require(result.document.stretch(at: Self.firstID))
        #expect(stretch.shortText == "A visita é na segunda.")
        #expect(result.document.expandedText == Self.body)
    }

    @Test("Escolha guardada e válida vira a frase curta")
    func appliesRecord() throws {
        let result = NoteFolding.fold(Self.body, record: Self.modelRecord())
        let stretch = try #require(result.document.stretch(at: Self.firstID))
        #expect(stretch.shortText == "Medir a parede norte.")
    }

    @Test("Escolha de um texto antigo é ignorada")
    func ignoresStaleRecord() throws {
        let edited = Self.body + "\n\nNovo parágrafo. Com duas frases."
        let result = NoteFolding.fold(edited, record: Self.modelRecord())
        #expect(try #require(result.document.stretch(at: Self.firstID)).shortText == "A visita é na segunda.")
        #expect(!Self.modelRecord().matches(edited))
    }

    @Test("Escolha que não cabe no texto (bloco ou frase inexistente) cai na primeira frase")
    func invalidChoiceFallsBack() throws {
        let bad = KeySentenceRecord(
            source: Self.body, choices: [2: SentenceChoice(sentenceID: SentenceID(segment: 2, index: 0), source: .model)])
        let result = NoteFolding.fold(Self.body, record: bad)
        #expect(try #require(result.document.stretch(at: Self.firstID)).shortText == "A visita é na segunda.")
    }

    @Test("Versão diferente do segmentador invalida as escolhas")
    func segmenterVersion() {
        let old = KeySentenceRecord(source: Self.body, choices: [:], segmenterVersion: TextSegmenter.version + 1)
        #expect(!old.matches(Self.body))
    }

    @Test("Registro com escolha e falha guardadas (como as versões com o modelo gravavam) volta igual")
    func recordRoundTrip() throws {
        let failure = KeySentenceFailure.modelUnavailable(.appleIntelligenceNotEnabled)
        let record = KeySentenceRecord(
            source: Self.body,
            choices: [0: SentenceChoice(sentenceID: SentenceID(segment: 0, index: 0), source: .firstSentenceAfterFailure(failure))],
            failures: [1: failure])
        let decoded = try JSONDecoder().decode(KeySentenceRecord.self, from: JSONEncoder().encode(record))
        #expect(decoded == record)
    }

    @Test("Sem a dobra, o texto fica todo à vista: nenhum trecho dobrado, e o texto expandido é a origem")
    func unfoldedHasNoStretch() throws {
        let result = NoteFolding.unfolded(Self.body)
        #expect(result.document.stretchIDs.isEmpty)
        #expect(result.document.expandedText == Self.body)
        // A mesma nota, pelo cartão, com e sem a dobra.
        let item = BoardItem(kind: .text, title: "T", text: Self.body)
        #expect(try #require(NoteFolding.fold(for: item, folds: false)).document.stretchIDs.isEmpty)
        #expect(try #require(NoteFolding.fold(for: item)).document.stretchIDs.count == 1)
    }

    @Test("Cartão salvo antes do campo novo continua abrindo")
    func decodesOldItems() throws {
        let item = BoardItem(kind: .text, title: "Antiga", text: Self.body)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
        json.removeValue(forKey: "keySentences")
        let decoded = try JSONDecoder().decode(BoardItem.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.keySentences == nil)
        #expect(decoded.text == Self.body)

        var withRecord = item
        withRecord.keySentences = Self.modelRecord()
        #expect(try JSONDecoder().decode(BoardItem.self, from: JSONEncoder().encode(withRecord)) == withRecord)
    }
}
