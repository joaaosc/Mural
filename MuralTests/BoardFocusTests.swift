import MuralKit
import Testing

@testable import Mural

/// O que esmaece e o que fica por cima no mural: pasta em foco, cartão arrastado, pasta de destino e filtro.
@MainActor
struct BoardFocusTests {
    private func card(_ kind: ItemKind) -> BoardItem {
        BoardItem(kind: kind, title: "\(kind)")
    }

    @Test("Sem foco nem filtro, nada esmaece e todos ficam na mesma camada")
    func plainBoardKeepsEveryCardEqual() {
        let focus = BoardFocus()
        for item in [card(.text), card(.sticky), card(.checklist), card(.folder)] {
            #expect(focus.emphasis(for: item) == 1)
            #expect(focus.layer(for: item) == 1)
        }
    }

    @Test("Foto fica abaixo de qualquer outro cartão, esmaecido ou não")
    func imageStaysBelowEveryOtherCard() {
        let photo = card(.image)
        let note = card(.text)
        let plain = BoardFocus()
        #expect(plain.layer(for: photo) < plain.layer(for: note))

        let filtered = BoardFocus(filter: .folders)
        #expect(filtered.emphasis(for: note) < 1, "controle: o cartão esmaece sob o filtro")
        #expect(filtered.layer(for: photo) < filtered.layer(for: note))
        #expect(filtered.layer(for: photo) == -2)

        let focused = BoardFocus(hoveredFolder: card(.folder).id)
        #expect(focused.layer(for: photo) < focused.layer(for: note))
    }

    @Test("Foto arrastada fica por cima de tudo")
    func draggedImageStaysOnTop() {
        let photo = card(.image)
        let focus = BoardFocus(dragged: photo.id)
        #expect(focus.layer(for: photo) == 4)
        #expect(focus.layer(for: card(.folder)) > 0)
    }

    @Test("Pasta em foco monta o véu e sobe acima dele; o resto do mural não muda de destaque nem de camada")
    func hoveredFolderRisesAboveTheVeil() {
        let folder = card(.folder)
        let note = card(.text)
        let focus = BoardFocus(hoveredFolder: folder.id)
        #expect(focus.hasVeil)
        #expect(focus.emphasis(for: folder) == 1)
        #expect(focus.layer(for: folder) == BoardFocus.aboveVeilLayer)
        #expect(focus.emphasis(for: note) == 1, "quem esmaece é o véu, não o destaque do cartão")
        #expect(focus.layer(for: note) == 1)
    }

    @Test("Cartão arrastado fica por cima de tudo e nunca esmaece, mesmo fora do filtro")
    func draggedCardStaysOnTopAndSolid() {
        let sticky = card(.sticky)
        let note = card(.text)
        // Controle: sem o arrasto, o filtro de pastas esmaeceria o post-it.
        #expect(BoardFocus(filter: .folders).emphasis(for: sticky) == 0.25)

        let focus = BoardFocus(dragged: sticky.id, filter: .folders)
        #expect(focus.emphasis(for: sticky) == 1)
        #expect(focus.layer(for: sticky) == 4)
        #expect(focus.emphasis(for: note) == 0.25, "o resto do mural continua sob o filtro")
        #expect(focus.layer(for: note) == 0)
    }

    @Test("Pasta arrastada que está em foco mantém o véu e fica no topo, acima dele")
    func draggedFolderInFocusKeepsTheVeil() {
        let folder = card(.folder)
        let note = card(.text)
        let focus = BoardFocus(hoveredFolder: folder.id, dragged: folder.id)
        #expect(focus.hasVeil)
        #expect(focus.emphasis(for: folder) == 1)
        #expect(focus.layer(for: folder) == BoardFocus.aboveVeilLayer + 2)
        #expect(focus.emphasis(for: note) == 1)
        #expect(focus.layer(for: note) == 1)
    }

    @Test("Pasta de destino nunca esmaece e fica abaixo do arrastado e acima da pasta em foco")
    func dropTargetStaysSolidBetweenDraggedAndFocusedFolder() {
        let sticky = card(.sticky)
        let target = card(.folder)
        let focused = card(.folder)
        let note = card(.text)
        // Controle: sem ser destino, a pasta esmaece fora do filtro.
        #expect(BoardFocus(filter: .tasks).emphasis(for: target) == 0.25)

        let focus = BoardFocus(hoveredFolder: focused.id, dragged: sticky.id, dropTarget: target.id, filter: .tasks)
        #expect(focus.emphasis(for: target) == 1, "o destino nunca esmaece")
        #expect(focus.layer(for: sticky) == BoardFocus.aboveVeilLayer + 2)
        #expect(focus.layer(for: target) == BoardFocus.aboveVeilLayer + 1)
        #expect(focus.layer(for: focused) == BoardFocus.aboveVeilLayer)
        #expect(focus.emphasis(for: note) == 0.25, "o resto do mural continua sob o filtro")
        #expect(focus.layer(for: note) == 0)
    }

    @Test("Com filtro, os destacados ficam à frente dos esmaecidos")
    func filterPutsHighlightedCardsInFront() {
        let list = card(.checklist)
        let note = card(.text)
        let focus = BoardFocus(filter: .tasks)
        #expect(focus.emphasis(for: list) == 1)
        #expect(focus.layer(for: list) == 1)
        #expect(focus.emphasis(for: note) == 0.25)
        #expect(focus.layer(for: note) == 0)
    }

    @Test("A camada aceita o destaque já calculado pelo canvas")
    func layerReusesProvidedEmphasis() {
        let item = card(.text)
        let focus = BoardFocus()

        #expect(focus.layer(for: item, emphasis: 0.25) == 0)
        #expect(focus.layer(for: item, emphasis: 1) == 1)
    }

    // MARK: O véu no lugar do filtro por cartão

    @Test(
        "Com pasta em foco, nenhum outro cartão muda de destaque nem de camada, com ou sem filtro",
        arguments: [BoardFocus(), BoardFocus(filter: .tasks), BoardFocus(filter: .folders, colorFilter: .red)])
    func focusLeavesEveryOtherCardAlone(resting: BoardFocus) {
        let folder = card(.folder)
        let others = [card(.text), card(.sticky), card(.checklist), card(.image), card(.video), card(.folder)]
        var focused = resting
        focused.hoveredFolder = folder.id
        for item in others {
            #expect(focused.emphasis(for: item) == resting.emphasis(for: item), "\(item.kind)")
            #expect(focused.layer(for: item) == resting.layer(for: item), "\(item.kind)")
        }
    }

    @Test("O véu fica acima dos textos livres e de qualquer cartão em repouso; pasta, destino e arrastado ficam acima dele, nessa ordem")
    func veilSitsBetweenTheBoardAndWhatStaysLit() {
        #expect(BoardFocus.veilLayer > BoardFocus.freeTextLayer)
        let restingLayers = [card(.text), card(.image), card(.folder)].map { BoardFocus().layer(for: $0) }
        #expect(restingLayers.allSatisfy { $0 < BoardFocus.freeTextLayer })

        let folder = card(.folder)
        let target = card(.folder)
        let dragged = card(.sticky)
        let focus = BoardFocus(hoveredFolder: folder.id, dragged: dragged.id, dropTarget: target.id)
        let folderLayer = focus.layer(for: folder)
        let targetLayer = focus.layer(for: target)
        let draggedLayer = focus.layer(for: dragged)
        #expect(folderLayer > BoardFocus.veilLayer)
        #expect(targetLayer > folderLayer)
        #expect(draggedLayer > targetLayer)
    }

    @Test("Sem pasta em foco não há véu, e o arrastado e o destino ficam nas camadas de sempre")
    func noFocusedFolderMeansNoVeil() {
        let dragged = card(.text)
        let target = card(.folder)
        let focus = BoardFocus(dragged: dragged.id, dropTarget: target.id, dropArmed: true, filter: .notes, colorFilter: .red)
        #expect(!focus.hasVeil)
        #expect(!BoardFocus().hasVeil)
        #expect(focus.layer(for: dragged) == 4)
        #expect(focus.layer(for: target) == 3)
    }
}
