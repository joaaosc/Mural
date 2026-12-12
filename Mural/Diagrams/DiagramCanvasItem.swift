import MuralKit
import SwiftUI

extension BoardDiagram {
    /// A caixa que o diagrama ocupa no mural, em pontos: o canto dos nós mais distantes, com um mínimo.
    var drawnSize: CGSize {
        CGSize(width: max(160, diagram.extent.width), height: max(80, diagram.extent.height))
    }
}

/// Mostra o diagrama gravado por uma versão anterior.
struct DiagramCanvasItem: View {
    let item: BoardDiagram

    private var accessibilityText: String {
        let labels = item.diagram.nodes.map(\.label).filter { !$0.isEmpty }
        let names = Dictionary(item.diagram.nodes.map { ($0.id, $0.label) }, uniquingKeysWith: { first, _ in first })
        // As ligações entram no rótulo ("A para B"): só os nós não dizem como o diagrama se conecta.
        let links = item.diagram.edges.compactMap { edge -> String? in
            guard let from = names[edge.source], let to = names[edge.target], !from.isEmpty, !to.isEmpty else { return nil }
            return String(
                localized: "\(from) para \(to)", comment: "Fala de uma ligação do diagrama. Os valores são os textos dos dois nós.")
        }
        guard !labels.isEmpty else {
            return String(localized: "Diagrama", comment: "Rótulo falado de um diagrama vazio no mural")
        }
        let nodeList = labels.joined(separator: ", ")
        guard !links.isEmpty else {
            return String(
                localized: "Diagrama: \(nodeList)",
                comment: "Rótulo falado do diagrama no mural sem ligações. Valor: lista dos textos dos nós.")
        }
        let linkList = links.joined(separator: ", ")
        return String(
            localized: "Diagrama: \(nodeList). Ligações: \(linkList)",
            comment: "Rótulo falado do diagrama no mural. Valores: lista dos textos dos nós e lista das ligações.")
    }

    var body: some View {
        let extent = item.diagram.extent
        let size = item.drawnSize
        DiagramPreview(diagram: item.diagram)
            .frame(width: extent.width, height: extent.height, alignment: .topLeading)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityIdentifier("diagram-\(item.id.uuidString)")
    }
}
