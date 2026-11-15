import Foundation
import MuralDiagram
import MuralKit
import MuralSync
import Testing

@Suite struct DiagramSyncTests {
    @Test func recordRoundTripAndInvalidGeometry() throws {
        let group = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Olá")]))
        let record = SyncFixtures.record(.diagram, name: group.id.uuidString, fields: try CardRecordMapping.fields(for: group))
        #expect(try CardRecordMapping.diagram(from: record) == group)
        var invalid = group
        invalid.diagram.nodes[0].width = 0
        #expect(throws: CardRecordMappingError.self) { try CardRecordMapping.fields(for: invalid) }
    }
}
