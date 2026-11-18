import Foundation
import MuralDiagram
import MuralKit
import MuralSync
import Testing

/// Diagramas entre dois Macs, pelo mesmo iCloud de mentira dos cartões.
@Suite("Diagramas entre dois Macs")
struct DiagramTwoMacsTests {
    private func diagram(_ label: String = "A", at x: Double = 0) -> BoardDiagram {
        BoardDiagram(
            position: BoardPoint(x: x, y: 0),
            diagram: Diagram(nodes: [.init(id: "A", label: label), .init(id: "B", label: "B", x: 200)]))
    }

    private func labels(_ board: Board) -> [String] {
        board.diagrams.flatMap { $0.diagram.nodes.map(\.label) }.sorted()
    }

    @Test("Criar um diagrama num Mac faz o outro receber o mesmo diagrama")
    func creationReachesTheOtherMac() async throws {
        let macs = try await TwoMacs.make()
        defer { macs.cleanUp() }
        try await macs.settle()
        let created = diagram()
        try await macs.owner.edit { $0.diagrams.append(created) }
        try await macs.settle()

        let guestBoard = await macs.guest.board
        #expect(guestBoard.diagrams.map(\.id) == [created.id])
        #expect(guestBoard.diagrams.first?.diagram == created.diagram)
        #expect(guestBoard.formatVersion == Board.diagramsFormatVersion)
    }

    @Test("Os dois editam o mesmo diagrama ao mesmo tempo: nenhuma das duas edições se perde")
    func simultaneousEditsKeepBoth() async throws {
        let base = diagram("Base")
        let macs = try await TwoMacs.make(board: Board(diagrams: [base]))
        defer { macs.cleanUp() }
        try await macs.settle()

        try await macs.owner.edit { $0.diagrams[0].diagram.nodes[0].label = "Do dono" }
        try await macs.guest.edit { $0.diagrams[0].diagram.nodes[0].label = "Da convidada" }
        try await macs.settle()

        let ownerLabels = labels(await macs.owner.board)
        let guestLabels = labels(await macs.guest.board)
        #expect(ownerLabels == guestLabels, "os dois Macs convergem")
        #expect(ownerLabels.contains("Do dono") && ownerLabels.contains("Da convidada"), "nenhuma edição some: \(ownerLabels)")
    }

    @Test("Apagar num Mac e editar no outro: o diagrama editado não some sem aviso")
    func deleteAndEditKeepsTheEdit() async throws {
        let base = diagram("Base")
        let macs = try await TwoMacs.make(board: Board(diagrams: [base]))
        defer { macs.cleanUp() }
        try await macs.settle()

        try await macs.owner.edit { $0.diagrams.removeAll() }
        try await macs.guest.edit { $0.diagrams[0].diagram.nodes[0].label = "Editado" }
        try await macs.settle()

        let ownerLabels = labels(await macs.owner.board)
        let guestLabels = labels(await macs.guest.board)
        #expect(ownerLabels == guestLabels, "os dois Macs convergem")
        #expect(ownerLabels.contains("Editado"), "a edição sobrevive à exclusão do outro lado: \(ownerLabels)")
    }

    @Test("Mural com a gravação suspensa (diagrama ilegível): a busca completa não se repete a cada busca na mesma sessão")
    func suspendedBoardIsNotFullFetchedAgainInTheSameSession() async throws {
        let macs = try await TwoMacs.make(board: Board(diagrams: [diagram("Base")]))
        defer { macs.cleanUp() }
        try await macs.settle()
        try await macs.owner.edit { $0.diagrams[0].diagram.nodes[0].label = "Do dono" }
        try await macs.owner.engine.sendChanges()

        // No Mac da convidada o mural não grava até a pessoa decidir: o host recusa por suspensão, e a busca da zona inteira
        // (que copiaria todos os arquivos) não acontece, nem nesta busca nem na seguinte.
        await macs.guest.host.failNextApply(3, with: BoardSyncHostError.persistenceSuspended)
        try await macs.guest.engine.fetchChanges()
        #expect(try await macs.guest.coordinator.zonesNeedingFullFetch().isEmpty, "a mesma recusa não copia a zona inteira")
        try await macs.guest.engine.fetchChanges()
        #expect(try await macs.guest.coordinator.zonesNeedingFullFetch().isEmpty)
        #expect(await macs.guest.coordinator.issues()[macs.guest.boardID] == .localSaveFailed, "o aviso continua")
        await macs.guest.host.failNextApply(0)

        // Reabrir o app tenta de novo.
        let restarted = BoardSyncCoordinator(scope: .shared, store: macs.guest.store, host: macs.guest.host)
        #expect(try await restarted.zonesNeedingFullFetch() == [macs.guestZone])

        // Uma junção que grava mostra que o mural voltou a aceitar: a busca completa volta e põe tudo em dia.
        try await macs.owner.edit { $0.diagrams[0].diagram.nodes[1].label = "Outra" }
        try await macs.settle()
        #expect(labels(await macs.guest.board) == labels(await macs.owner.board))
        #expect(labels(await macs.guest.board) == ["Do dono", "Outra"])
        #expect(try await macs.guest.coordinator.zonesNeedingFullFetch().isEmpty)
        #expect(await macs.guest.coordinator.issues()[macs.guest.boardID] == nil)
    }

    @Test("Depois de a gravação voltar (diagramas ilegíveis removidos), o coordenador esquece a recusa e a busca completa volta já")
    func forgettingTheSuspensionBringsTheFullFetchBack() async throws {
        let macs = try await TwoMacs.make(board: Board(diagrams: [diagram("Base")]))
        defer { macs.cleanUp() }
        try await macs.settle()
        try await macs.owner.edit { $0.diagrams[0].diagram.nodes[0].label = "Do dono" }
        try await macs.owner.engine.sendChanges()
        await macs.guest.host.failNextApply(1, with: BoardSyncHostError.persistenceSuspended)
        try await macs.guest.engine.fetchChanges()
        #expect(try await macs.guest.coordinator.zonesNeedingFullFetch().isEmpty)

        // O app avisa depois da gravação local; sem outro Mac editar, a busca seguinte já traz o que foi recusado.
        #expect(await macs.guest.coordinator.forgetSuspension(of: macs.guest.boardID))
        #expect(try await macs.guest.coordinator.zonesNeedingFullFetch() == [macs.guestZone])
        #expect(!(await macs.guest.coordinator.forgetSuspension(of: macs.guest.boardID)), "não havia mais recusa")
        try await macs.guest.engine.fetchChanges()
        #expect(labels(await macs.guest.board) == ["B", "Do dono"])
        #expect(await macs.guest.coordinator.issues()[macs.guest.boardID] == nil)
    }

    @Test("Falha passageira do host (disco cheio, janela fechando): a busca completa é repetida na busca seguinte")
    func transientHostFailureIsRetriedOnTheNextFetch() async throws {
        let macs = try await TwoMacs.make(board: Board(diagrams: [diagram("Base")]))
        defer { macs.cleanUp() }
        try await macs.settle()
        try await macs.owner.edit { $0.diagrams[0].diagram.nodes[0].label = "Do dono" }
        try await macs.owner.engine.sendChanges()

        // A leva comum e a primeira busca completa falham; a busca seguinte tenta a zona inteira de novo e põe tudo em dia.
        await macs.guest.host.failNextApply(2)
        try await macs.guest.engine.fetchChanges()
        #expect(try await macs.guest.coordinator.zonesNeedingFullFetch() == [macs.guestZone])
        try await macs.guest.engine.fetchChanges()
        #expect(try await macs.guest.coordinator.zonesNeedingFullFetch() == [macs.guestZone], "a busca seguinte tenta de novo")
        try await macs.guest.engine.fetchChanges()
        #expect(try await macs.guest.coordinator.zonesNeedingFullFetch().isEmpty)
        #expect(labels(await macs.guest.board) == ["B", "Do dono"])
        #expect(await macs.guest.coordinator.issues()[macs.guest.boardID] == nil)
    }

    @Test("O teto de 1 000 diagramas vale também para o que chega pelo iCloud")
    func arrivingDiagramsAreCapped() async throws {
        let many = (0..<1_005).map { diagram("N\($0)", at: Double($0)) }
        let macs = try await TwoMacs.make(board: Board(diagrams: many))
        defer { macs.cleanUp() }
        try await macs.settle()
        #expect(await macs.guest.board.diagrams.count <= 1_000)
    }
}
