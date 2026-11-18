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

    @Test("Mural que não grava (diagrama ilegível): a busca completa que falhou não se repete a cada busca na mesma sessão")
    func failedFullFetchIsNotRepeatedInTheSameSession() async throws {
        let macs = try await TwoMacs.make(board: Board(diagrams: [diagram("Base")]))
        defer { macs.cleanUp() }
        try await macs.settle()
        try await macs.owner.edit { $0.diagrams[0].diagram.nodes[0].label = "Do dono" }
        try await macs.owner.engine.sendChanges()

        // No Mac da convidada o mural não grava: a leva comum falha e marca a busca completa, que também falha.
        await macs.guest.host.failNextApply(2)
        try await macs.guest.engine.fetchChanges()
        #expect(try await macs.guest.coordinator.zonesNeedingFullFetch() == [macs.guestZone])
        try await macs.guest.engine.fetchChanges()
        #expect(try await macs.guest.coordinator.zonesNeedingFullFetch().isEmpty, "a mesma falha não copia a zona inteira de novo")
        #expect(await macs.guest.coordinator.issues()[macs.guest.boardID] == .localSaveFailed, "o aviso continua")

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

    @Test("O teto de 1 000 diagramas vale também para o que chega pelo iCloud")
    func arrivingDiagramsAreCapped() async throws {
        let many = (0..<1_005).map { diagram("N\($0)", at: Double($0)) }
        let macs = try await TwoMacs.make(board: Board(diagrams: many))
        defer { macs.cleanUp() }
        try await macs.settle()
        #expect(await macs.guest.board.diagrams.count <= 1_000)
    }
}
