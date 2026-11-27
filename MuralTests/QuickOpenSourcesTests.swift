import Foundation
import MuralKit
import Testing

@testable import Mural

/// De onde o Abrir Rápido tira a trilha de pastas de cada cartão: o mesmo resultado de `Board.ancestors(of:)`, sem o custo
/// quadrático que travava o painel em murais grandes.
@Suite("Trilha de pastas do Abrir Rápido")
@MainActor
struct QuickOpenSourcesTests {
    @Test("A trilha vai da pasta de cima à mais próxima, só passa por pastas e para em pai ausente ou repetido")
    func trailsFollowTheAncestorRules() {
        let outer = BoardItem(kind: .folder, title: "Casa")
        let inner = BoardItem(kind: .folder, title: "Cozinha", parentID: outer.id)
        let card = BoardItem(kind: .text, title: "Receita", parentID: inner.id)
        let loose = BoardItem(kind: .text, title: "Solto")
        // Pai que não é pasta: a trilha não passa por ele.
        let note = BoardItem(kind: .text, title: "Nota")
        let underNote = BoardItem(kind: .text, title: "Filho de nota", parentID: note.id)
        // Pai que não existe mais (dado corrompido).
        let orphan = BoardItem(kind: .text, title: "Órfão", parentID: UUID())
        // Ciclo entre duas pastas (dado corrompido): termina e repete cada pasta uma vez só.
        var first = BoardItem(kind: .folder, title: "A")
        let second = BoardItem(kind: .folder, title: "B", parentID: first.id)
        first.parentID = second.id
        let board = Board(items: [outer, inner, card, loose, note, underNote, orphan, first, second])

        let trails = QuickOpenSources.folderTrails(in: board)

        #expect(trails[card.id] == "Casa › Cozinha")
        #expect(trails[inner.id] == "Casa")
        #expect(trails[loose.id] == "")
        #expect(trails[underNote.id] == "")
        #expect(trails[orphan.id] == "")
        for item in board.items {
            #expect(
                trails[item.id] == board.ancestors(of: item.id).reversed().map(\.title).joined(separator: " › "),
                "\(item.title)")
        }
    }

    @Test("Foto e vídeo sem título ficam fora do ⌘K; com título entram")
    func untitledMediaIsLeftOutOfQuickOpen() {
        #expect(QuickOpenSources.listedTitle(of: BoardItem(kind: .image, title: "")) == nil)
        #expect(QuickOpenSources.listedTitle(of: BoardItem(kind: .video, title: "  ")) == nil)
        #expect(QuickOpenSources.listedTitle(of: BoardItem(kind: .image, title: " Praia ")) == "Praia")
    }

    @Test("Dez mil cartões em três níveis de pasta montam as trilhas sem custo quadrático")
    func tenThousandCardsBuildQuickly() {
        let top = BoardItem(kind: .folder, title: "Nível 1")
        let middle = BoardItem(kind: .folder, title: "Nível 2", parentID: top.id)
        let bottom = BoardItem(kind: .folder, title: "Nível 3", parentID: middle.id)
        var items = [top, middle, bottom]
        for number in 0..<10_000 {
            items.append(BoardItem(kind: .text, title: "Cartão \(number)", parentID: bottom.id))
        }
        let board = Board(items: items)

        var trails: [UUID: String] = [:]
        let elapsed = ContinuousClock().measure { trails = QuickOpenSources.folderTrails(in: board) }

        #expect(trails.count == items.count)
        #expect(trails[items.last!.id] == "Nível 1 › Nível 2 › Nível 3")
        // A busca linear por pai levava vários segundos aqui; o dicionário leva dezenas de milissegundos (folga para a máquina cheia).
        #expect(elapsed < .milliseconds(500))
    }
}
