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

    @Test func arrivingRecordBeyondCeilingsIsRefused() throws {
        let group = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Olá")]))
        var fields = try CardRecordMapping.fields(for: group)
        guard case .data(let data)? = fields[CloudSchema.Key.diagram.rawValue] else {
            Issue.record("o registro não traz o diagrama")
            return
        }
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"x\":0", with: "\"x\":9000000")
        #expect(text != String(decoding: data, as: UTF8.self))
        fields[CloudSchema.Key.diagram.rawValue] = .data(Data(text.utf8))
        let record = SyncFixtures.record(.diagram, name: group.id.uuidString, fields: fields)
        #expect(throws: CardRecordMappingError.self) { try CardRecordMapping.diagram(from: record) }
    }
}
