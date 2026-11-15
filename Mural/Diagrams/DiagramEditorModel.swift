import AppKit
import MuralDiagram
import Observation
import SwiftUI

/// O estado do editor de diagramas, usado pelo painel da barra lateral e pela folha do diagrama que já está no mural. As
/// operações vivem em `Diagram` (pacote, com testes); aqui só se guardam a seleção, o texto Mermaid e o zoom, e cada mudança
/// passa por essas operações: o diagrama nunca fica inválido nem com cor pela metade.
@Observable
final class DiagramEditorModel {
    enum ColorKind: CaseIterable {
        case fill, stroke, text

        var title: String {
            switch self {
            case .fill: "Preenchimento"
            case .stroke: "Contorno"
            case .text: "Texto"
            }
        }

        var keyPath: WritableKeyPath<Diagram.Node, String?> {
            switch self {
            case .fill: \.style.fill
            case .stroke: \.style.stroke
            case .text: \.style.color
            }
        }
    }

    /// Menor lado de um nó ao redimensionar, em pontos do diagrama.
    static let minimumSide = 40.0

    private(set) var diagram: Diagram {
        didSet { isValid = diagram.isValid }
    }
    private(set) var isValid: Bool
    var selectedID: String?
    var source = ""
    var error: String?
    var zoom = 1.0
    var layoutDirection: Diagram.Direction
    var connectFrom: String?
    var connectTo: String?

    init(diagram: Diagram = Diagram()) {
        self.diagram = diagram
        self.isValid = diagram.isValid
        self.layoutDirection = diagram.direction
    }

    var selectedNode: Diagram.Node? { selectedID.flatMap { diagram.node(id: $0) } }

    /// O diagrama pronto para ir ao mural: posições a partir da origem (nó com x ou y negativo ficaria fora da área clicável).
    var finalDiagram: Diagram {
        var copy = diagram
        copy.normalizeToOrigin()
        return copy
    }

    func replace(with newDiagram: Diagram) {
        diagram = newDiagram
        selectedID = nil
        error = nil
    }

    // MARK: Nós

    func addNode(_ shape: Diagram.Shape) {
        let title: String
        switch shape {
        case .rectangle: title = "Retângulo"
        case .diamond: title = "Losango"
        case .circle: title = "Círculo"
        }
        if let id = diagram.addNode(shape: shape, label: title) { selectedID = id }
    }

    func removeSelectedNode() {
        guard let id = selectedID, diagram.removeNode(id: id) else { return }
        selectedID = nil
        connectFrom = connectFrom == id ? nil : connectFrom
        connectTo = connectTo == id ? nil : connectTo
    }

    func move(_ id: String, by delta: CGSize) {
        diagram.updateNode(id: id) {
            $0.x += delta.width
            $0.y += delta.height
        }
    }

    func resize(_ id: String, by delta: CGSize) {
        diagram.updateNode(id: id) {
            $0.width = max(Self.minimumSide, $0.width + delta.width)
            $0.height = max(Self.minimumSide, $0.height + delta.height)
        }
    }

    /// Binding por id: lê e escreve o nó que tem esse id agora, e não uma posição da lista guardada de antes.
    func binding<Value>(_ id: String, _ keyPath: WritableKeyPath<Diagram.Node, Value>, default fallback: Value) -> Binding<Value> {
        Binding(
            get: { self.diagram.node(id: id)?[keyPath: keyPath] ?? fallback },
            set: { value in self.diagram.updateNode(id: id) { $0[keyPath: keyPath] = value } })
    }

    // MARK: Cores e fonte

    func colorBinding(_ id: String, _ kind: ColorKind, fallback: Color) -> Binding<Color> {
        Binding(
            get: { self.diagram.node(id: id)?[keyPath: kind.keyPath].flatMap { Color(diagramHex: $0) } ?? fallback },
            set: { color in
                // Só um valor completo vai ao modelo.
                guard let hex = color.diagramHex else { return }
                self.diagram.updateNode(id: id) { $0[keyPath: kind.keyPath] = hex }
            })
    }

    func hasColor(_ id: String, _ kind: ColorKind) -> Bool { diagram.node(id: id)?[keyPath: kind.keyPath] != nil }

    func clearColor(_ id: String, _ kind: ColorKind) {
        diagram.updateNode(id: id) { $0[keyPath: kind.keyPath] = nil }
    }

    /// A família da fonte; vazio é a fonte do sistema.
    func fontFamilyBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { self.diagram.node(id: id)?.fontName ?? "" },
            set: { name in self.diagram.updateNode(id: id) { $0.fontName = name.isEmpty ? nil : name } })
    }

    // MARK: Conexões

    func connect() {
        guard let from = connectFrom ?? selectedID, let to = connectTo else { return }
        diagram.connect(from: from, to: to)
    }

    func removeEdge(at index: Int) { diagram.removeEdge(at: index) }

    func arrowBinding(at index: Int) -> Binding<Bool> {
        Binding(
            get: { self.diagram.edges.indices.contains(index) ? self.diagram.edges[index].arrow : true },
            set: { self.diagram.setArrow($0, onEdgeAt: index) })
    }

    func edgeLabelBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { self.diagram.edges.indices.contains(index) ? (self.diagram.edges[index].label ?? "") : "" },
            set: { self.diagram.setLabel($0, onEdgeAt: index) })
    }

    func reorganize() { diagram.reorganize(direction: layoutDirection) }

    // MARK: Mermaid

    func generateMermaid() {
        do {
            source = try Mermaid.export(diagram)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func applyMermaid() {
        do {
            var draft = try DiagramDraft(diagram: diagram)
            draft.source = source
            if draft.apply() {
                diagram = draft.diagram
                layoutDirection = diagram.direction
                if let id = selectedID, diagram.node(id: id) == nil { selectedID = nil }
                error = nil
            } else {
                error = draft.error?.errorDescription
            }
        } catch { self.error = error.localizedDescription }
    }

    func copyMermaid() {
        if source.isEmpty { generateMermaid() }
        guard error == nil else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(source, forType: .string)
    }
}

extension Color {
    /// `#RRGGBB` para cores do ColorPicker; `nil` se a cor não converte para sRGB.
    var diagramHex: String? {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }

    init?(diagramHex value: String) {
        guard Diagram.isHexColor(value), let rgb = UInt(value.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
