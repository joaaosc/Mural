import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Cartão apagado se desfaz")
@MainActor
struct CardDissolveTests {
    private func item(_ kind: ItemKind = .sticky) -> BoardItem {
        BoardItem(kind: kind, title: "Cartão")
    }

    private func departure(_ item: BoardItem, after: UUID? = nil, before: UUID? = nil, index: Int = 0) -> CardMoments.Departure {
        CardMoments.Departure(item: item, after: after, before: before, index: index)
    }

    private func makeModel(with items: [BoardItem]) -> BoardModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralDissolve-\(UUID().uuidString)")
        return BoardModel(board: Board(items: items), store: BoardStore(directory: directory), persistence: .deferred)
    }

    @Test("Apagar guarda o cartão e começa o momento de desfazer na caixa dele, com a duração")
    func dissolveStartsTheMoment() throws {
        let moments = CardMoments()
        let card = item(.text)
        moments.dissolve([departure(card)], now: 10)
        #expect(moments.isDeparting(card.id))
        let moment = try #require(moments.moment(for: card.id))
        #expect(moment.kind == .dissolve && moment.startedAt == 10)
        #expect(moment.duration == CardMoments.dissolveDuration && moment.duration <= 0.35)
    }

    @Test("Até 8 cartões se desfazem; apagar mais que isso some seco, e a pasta nunca se desfaz")
    func capAndKinds() {
        let moments = CardMoments()
        let few = (0..<CardMoments.maximumAtOnce).map { _ in item() }
        moments.dissolve(few.map { departure($0) }, now: 1)
        #expect(few.allSatisfy { moments.isDeparting($0.id) })

        let over = (0...CardMoments.maximumAtOnce).map { _ in item() }
        moments.dissolve(over.map { departure($0) }, now: 2)
        #expect(over.allSatisfy { !moments.isDeparting($0.id) && moments.moment(for: $0.id) == nil })

        // A pasta mostra o que já saiu do modelo; o vídeo se desfaz como os outros.
        let video = item(.video)
        let folder = item(.folder)
        let note = item(.text)
        moments.dissolve([video, folder, note].map { departure($0) }, now: 3)
        #expect(moments.isDeparting(video.id) && !moments.isDeparting(folder.id) && moments.isDeparting(note.id))
    }

    @Test("O canvas desenha o cartão que se desfaz enquanto o modelo não o tem; se ele voltou, não aparece em dobro")
    func drawingKeepsTheDepartingCard() {
        let stay = item()
        let gone = item(.text)
        let model = makeModel(with: [stay])
        let moments = CardMoments()
        moments.dissolve([departure(gone, after: stay.id)], now: 1)
        #expect(moments.drawing([stay], in: model).map(\.id) == [stay.id, gone.id])

        // O desfazer devolveu o cartão ao modelo: a lista do modelo já o traz.
        let restored = makeModel(with: [stay, gone])
        #expect(moments.drawing([stay, gone], in: restored).map(\.id) == [stay.id, gone.id])
        // Sem cartão nenhum se desfazendo, a lista é a mesma.
        #expect(CardMoments().drawing([stay], in: model).map(\.id) == [stay.id])
    }

    @Test("O cartão que se desfaz volta ao ponto da pilha em que estava, e não pula para cima dos vizinhos")
    func drawingKeepsTheStackOrder() {
        let first = item()
        let second = item()
        let third = item()
        let gone = item(.text)
        let model = makeModel(with: [first, second, third])
        let moments = CardMoments()

        // Estava entre o primeiro e o segundo.
        moments.dissolve([departure(gone, after: first.id, before: second.id, index: 1)], now: 1)
        #expect(moments.drawing([first, second, third], in: model).map(\.id) == [first.id, gone.id, second.id, third.id])

        // O que vinha antes saiu da tela (fora do recorte): entra antes do que vinha depois.
        let other = CardMoments()
        other.dissolve([departure(gone, after: UUID(), before: second.id, index: 1)], now: 1)
        #expect(other.drawing([second, third], in: model).map(\.id) == [gone.id, second.id, third.id])

        // Nenhum dos dois à vista: por último.
        let lone = CardMoments()
        lone.dissolve([departure(gone, after: UUID(), before: UUID(), index: 1)], now: 1)
        #expect(lone.drawing([second, third], in: model).map(\.id) == [second.id, third.id, gone.id])

        // Dois apagados lado a lado voltam em ordem, mesmo com o segundo dependendo do primeiro.
        let pair = CardMoments()
        let next = item(.text)
        pair.dissolve(
            [
                departure(next, after: gone.id, before: second.id, index: 2),
                departure(gone, after: first.id, before: next.id, index: 1),
            ], now: 1)
        #expect(pair.drawing([first, second, third], in: model).map(\.id) == [first.id, gone.id, next.id, second.id, third.id])
    }

    @Test("Um momento novo no cartão (a chegada do desfazer) tira ele da lista dos que se desfazem")
    func arrivalCancelsTheDeparture() {
        let moments = CardMoments()
        let card = item(.text)
        moments.dissolve([departure(card)], now: 1)
        moments.start(.arrival, for: [card.id], now: 1.1)
        #expect(!moments.isDeparting(card.id))
        #expect(moments.moment(for: card.id)?.kind == .arrival)
        // Mesmo que o desfazer devolva mais cartões que o teto (nenhum toca), o que voltou sai da lista.
        let other = item(.text)
        moments.dissolve([departure(other)], now: 2)
        let many = [other.id] + (0..<20).map { _ in UUID() }
        moments.start(.arrival, for: many, now: 2.1)
        #expect(!moments.isDeparting(other.id))
    }

    @Test("O prazo de uma exclusão anterior não encerra uma segunda exclusão do mesmo cartão")
    func staleDepartureDeadlineDoesNotFinishNewDissolve() throws {
        let moments = CardMoments()
        let card = item(.text)
        moments.dissolve([departure(card)], now: 1)
        let firstSerial = try #require(moments.moment(for: card.id)?.serial)
        moments.start(.arrival, for: [card.id], now: 1.1)
        moments.dissolve([departure(card)], now: 1.2)
        let secondSerial = try #require(moments.moment(for: card.id)?.serial)

        moments.finishDeparture(of: [card.id], serials: [card.id: firstSerial])

        #expect(secondSerial != firstSerial)
        #expect(moments.isDeparting(card.id))
        #expect(moments.moment(for: card.id)?.serial == secondSerial)
    }

    @Test("Terminado o momento, o cartão sai da lista e a caixa é esquecida, mas a de quem voltou com outro momento fica")
    func finishForgetsTheSlot() {
        let moments = CardMoments()
        let done = item(.text)
        let back = item(.text)
        moments.dissolve([departure(done), departure(back)], now: 1)
        moments.start(.arrival, for: [back.id], now: 1.1)
        moments.finishDeparture(of: [done.id, back.id])
        #expect(!moments.isDeparting(done.id) && moments.moment(for: done.id) == nil)
        #expect(moments.moment(for: back.id)?.kind == .arrival)
    }

    @Test("O momento termina sozinho, um pouco depois do fim da animação")
    func endsByItself() async throws {
        let moments = CardMoments()
        let card = item(.text)
        moments.dissolve([departure(card)])
        #expect(moments.isDeparting(card.id))
        // Espera pela condição, com folga: com a suíte inteira (ou um build) disputando a máquina, um prazo justo falhava por carga.
        let deadline = ContinuousClock.now + .seconds(10)
        while moments.isDeparting(card.id), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(!moments.isDeparting(card.id))
    }
}
