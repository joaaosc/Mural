import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Cartão apagado se desfaz em grão")
@MainActor
struct CardDissolveTests {
    private func item(_ kind: ItemKind = .sticky) -> BoardItem {
        BoardItem(kind: kind, title: "Cartão")
    }

    private func makeModel(with items: [BoardItem]) -> BoardModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralDissolve-\(UUID().uuidString)")
        return BoardModel(board: Board(items: items), store: BoardStore(directory: directory), persistence: .deferred)
    }

    @Test("Apagar guarda o cartão e começa o momento de desfazer na caixa dele, com a duração e o modo do shader")
    func dissolveStartsTheMoment() throws {
        let moments = CardMoments()
        let card = item(.text)
        moments.dissolve([card], now: 10)
        #expect(moments.isDeparting(card.id))
        let moment = try #require(moments.moment(for: card.id))
        #expect(moment.kind == .dissolve && moment.mode == 3 && moment.startedAt == 10)
        #expect(moment.duration == CardMoments.dissolveDuration && moment.duration <= 0.35)
    }

    @Test("Até 8 cartões se desfazem; apagar mais que isso some seco, e vídeo e pasta nunca se desfazem")
    func capAndKinds() {
        let moments = CardMoments()
        let few = (0..<CardMoments.maximumAtOnce).map { _ in item() }
        moments.dissolve(few, now: 1)
        #expect(few.allSatisfy { moments.isDeparting($0.id) })

        let over = (0...CardMoments.maximumAtOnce).map { _ in item() }
        moments.dissolve(over, now: 2)
        #expect(over.allSatisfy { !moments.isDeparting($0.id) && moments.moment(for: $0.id) == nil })

        // O vídeo é do AppKit (não desenha sob filtro) e a pasta mostra o que já saiu do modelo.
        let video = item(.video)
        let folder = item(.folder)
        let note = item(.text)
        moments.dissolve([video, folder, note], now: 3)
        #expect(!moments.isDeparting(video.id) && !moments.isDeparting(folder.id) && moments.isDeparting(note.id))
    }

    @Test("O canvas desenha o cartão que se desfaz enquanto o modelo não o tem; se ele voltou, não aparece em dobro")
    func drawingKeepsTheDepartingCard() {
        let stay = item()
        let gone = item(.text)
        let model = makeModel(with: [stay])
        let moments = CardMoments()
        moments.dissolve([gone], now: 1)
        #expect(moments.drawing([stay], in: model).map(\.id) == [stay.id, gone.id])

        // O desfazer devolveu o cartão ao modelo: a lista do modelo já o traz.
        let restored = makeModel(with: [stay, gone])
        #expect(moments.drawing([stay, gone], in: restored).map(\.id) == [stay.id, gone.id])
        // Sem cartão nenhum se desfazendo, a lista é a mesma.
        #expect(CardMoments().drawing([stay], in: model).map(\.id) == [stay.id])
    }

    @Test("Um momento novo no cartão (a chegada do desfazer) tira ele da lista dos que se desfazem")
    func arrivalCancelsTheDeparture() {
        let moments = CardMoments()
        let card = item(.text)
        moments.dissolve([card], now: 1)
        moments.start(.arrival, for: [card.id], now: 1.1)
        #expect(!moments.isDeparting(card.id))
        #expect(moments.moment(for: card.id)?.kind == .arrival)
        // Mesmo que o desfazer devolva mais cartões que o teto (nenhum toca), o que voltou sai da lista.
        let other = item(.text)
        moments.dissolve([other], now: 2)
        let many = [other.id] + (0..<20).map { _ in UUID() }
        moments.start(.arrival, for: many, now: 2.1)
        #expect(!moments.isDeparting(other.id))
    }

    @Test("Terminado o grão, o cartão sai da lista e a caixa é esquecida, mas a de quem voltou com outro momento fica")
    func finishForgetsTheSlot() {
        let moments = CardMoments()
        let done = item(.text)
        let back = item(.text)
        moments.dissolve([done, back], now: 1)
        moments.start(.arrival, for: [back.id], now: 1.1)
        moments.finishDeparture(of: [done.id, back.id])
        #expect(!moments.isDeparting(done.id) && moments.moment(for: done.id) == nil)
        #expect(moments.moment(for: back.id)?.kind == .arrival)
    }

    @Test("O grão termina sozinho, um pouco depois do fim da animação")
    func endsByItself() async throws {
        let moments = CardMoments()
        let card = item(.text)
        moments.dissolve([card])
        #expect(moments.isDeparting(card.id))
        try await Task.sleep(for: .seconds(CardMoments.dissolveDuration + 0.4))
        #expect(!moments.isDeparting(card.id))
    }
}
