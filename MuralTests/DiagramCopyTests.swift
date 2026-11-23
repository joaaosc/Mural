import AppKit
import Foundation
import MuralDiagram
import Testing

@testable import Mural

@Suite("Copiar como Mermaid")
@MainActor
struct DiagramCopyTests {
    @Test("Duas cópias seguidas: fica a última, mesmo quando a primeira, de um diagrama grande, termina a conversão depois")
    func theLastCopyWins() async throws {
        // Uma área de transferência só do teste: a geral é a da pessoa.
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MuralTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        // Nos tetos (mil nós, três mil ligações) a conversão leva meio segundo; a do diagrama pequeno, quase nada.
        let big = Diagram(
            nodes: (0..<1_000).map { Diagram.Node(id: "N\($0)", label: "Nó \($0)") },
            edges: (0..<3_000).map { Diagram.Edge(source: "N\($0 % 1_000)", target: "N\(($0 / 1_000 + 1 + $0) % 1_000)") })
        let small = Diagram(nodes: [.init(id: "A", label: "pequeno")])
        let expected = try Mermaid.export(small)

        let first = DiagramCanvasItem.copyMermaid(of: big, to: pasteboard)
        let second = DiagramCanvasItem.copyMermaid(of: small, to: pasteboard)
        await first.value
        await second.value
        #expect(pasteboard.string(forType: .string) == expected, "a área de transferência fica com a última cópia")
    }
}
