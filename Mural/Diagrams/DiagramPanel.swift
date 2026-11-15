import CoreTransferable
import MuralDiagram
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let muralDiagram = UTType(exportedAs: "com.joaocosta.mural.diagram", conformingTo: .data)
}

nonisolated struct DiagramTransfer: Codable, Transferable, Sendable {
    let diagram: Diagram
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .muralDiagram)
    }
}

/// O que o painel de diagramas edita antes de o diagrama ir para o mural.
struct DiagramPanelDraft {
    var diagram = Diagram()
    var selected: String?
    var source = ""
    var error: String?
}

struct DiagramPanel: View {
    @Bindable var tabs: MuralTabs

    // Leitura e escrita vão ao rascunho de `MuralTabs`; `tabs` é uma classe, então o `set` não precisa de `mutating`.
    private var diagram: Diagram {
        get { tabs.diagramDraft.diagram }
        nonmutating set { tabs.diagramDraft.diagram = newValue }
    }
    private var selected: String? {
        get { tabs.diagramDraft.selected }
        nonmutating set { tabs.diagramDraft.selected = newValue }
    }
    private var source: String {
        get { tabs.diagramDraft.source }
        nonmutating set { tabs.diagramDraft.source = newValue }
    }
    private var error: String? {
        get { tabs.diagramDraft.error }
        nonmutating set { tabs.diagramDraft.error = newValue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Diagramas").font(.headline)
                HStack {
                    addButton("Retângulo", symbol: "rectangle", shape: .rectangle)
                    addButton("Losango", symbol: "diamond", shape: .diamond)
                    addButton("Círculo", symbol: "circle", shape: .circle)
                }
                if let index = diagram.nodes.firstIndex(where: { $0.id == selected }) {
                    TextField("Texto", text: $tabs.diagramDraft.diagram.nodes[index].label)
                    TextField(
                        "Cor de preenchimento (#RRGGBB)",
                        text: Binding(
                            get: { diagram.nodes[index].style.fill ?? "" }, set: { diagram.nodes[index].style.fill = $0.isEmpty ? nil : $0 }
                        ))
                    TextField(
                        "Fonte",
                        text: Binding(
                            get: { diagram.nodes[index].fontName ?? "" }, set: { diagram.nodes[index].fontName = $0.isEmpty ? nil : $0 }))
                    Stepper(
                        "Tamanho: \(Int(diagram.nodes[index].fontSize))", value: $tabs.diagramDraft.diagram.nodes[index].fontSize,
                        in: 8...96)
                    Button("Remover nó", role: .destructive) {
                        let id = diagram.nodes.remove(at: index).id
                        diagram.edges.removeAll { $0.source == id || $0.target == id }
                        selected = nil
                    }
                }
                DiagramPreview(
                    diagram: diagram, selected: selected, onSelect: { selected = $0 },
                    onMove: { id, delta in
                        guard let index = diagram.nodes.firstIndex(where: { $0.id == id }) else { return }
                        diagram.nodes[index].x += delta.width
                        diagram.nodes[index].y += delta.height
                    }
                )
                .frame(height: 180).clipped()
                Text("Arraste o diagrama para o mural")
                    .font(.caption).foregroundStyle(.secondary)
                Label("Arrastar diagrama", systemImage: "hand.draw")
                    .padding(8).background(.regularMaterial, in: .rect(cornerRadius: 8))
                    .draggable(DiagramTransfer(diagram: diagram))
                    .disabled(diagram.nodes.isEmpty || tabs.selected?.session.canDraw != true)
                Divider()
                Text("Mermaid").font(.headline)
                TextEditor(text: $tabs.diagramDraft.source).font(.system(.caption, design: .monospaced)).frame(height: 110)
                HStack {
                    Button("Aplicar") {
                        do {
                            var draft = try DiagramDraft(diagram: diagram)
                            draft.source = source
                            if draft.apply() {
                                diagram = draft.diagram
                                error = nil
                            } else {
                                error = draft.error?.errorDescription
                            }
                        } catch { tabs.diagramDraft.error = error.localizedDescription }
                    }
                    Button("Gerar") {
                        do {
                            source = try Mermaid.export(diagram)
                            error = nil
                        } catch { tabs.diagramDraft.error = error.localizedDescription }
                    }
                }
                if let error { Text(error).foregroundStyle(.red).font(.caption) }
            }.padding(18)
        }
    }

    private func addButton(_ title: String, symbol: String, shape: Diagram.Shape) -> some View {
        Button(title, systemImage: symbol) {
            let id = "n" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
            diagram.nodes.append(
                .init(
                    id: id, label: title, shape: shape, x: Double(diagram.nodes.count % 2) * 180, y: Double(diagram.nodes.count / 2) * 100))
            selected = id
        }.labelStyle(.iconOnly).help(title)
    }
}

struct DiagramPreview: View {
    let diagram: Diagram
    var selected: String? = nil
    var onSelect: ((String) -> Void)? = nil
    var onMove: ((String, CGSize) -> Void)? = nil
    /// A capa desenha só formas e linhas: texto pequeno demais para ler custa desenho sem informação.
    var showsText = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                // Um dicionário por desenho: procurar o nó de cada aresta na lista custaria nós × arestas.
                let nodesByID = Dictionary(diagram.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                for edge in diagram.edges {
                    guard let a = nodesByID[edge.source], let b = nodesByID[edge.target] else { continue }
                    var line = Path()
                    line.move(to: CGPoint(x: a.x + a.width / 2, y: a.y + a.height / 2))
                    line.addLine(to: CGPoint(x: b.x + b.width / 2, y: b.y + b.height / 2))
                    context.stroke(line, with: .foreground, lineWidth: 2)
                    let start = CGPoint(x: a.x + a.width / 2, y: a.y + a.height / 2)
                    let end = CGPoint(x: b.x + b.width / 2, y: b.y + b.height / 2)
                    if edge.arrow {
                        let angle = atan2(end.y - start.y, end.x - start.x)
                        let tip = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
                        var arrow = Path()
                        arrow.move(to: CGPoint(x: tip.x - 10 * cos(angle - 0.5), y: tip.y - 10 * sin(angle - 0.5)))
                        arrow.addLine(to: tip)
                        arrow.addLine(to: CGPoint(x: tip.x - 10 * cos(angle + 0.5), y: tip.y - 10 * sin(angle + 0.5)))
                        context.stroke(arrow, with: .foreground, lineWidth: 2)
                    }
                    if showsText, let label = edge.label, !label.isEmpty {
                        context.draw(Text(label).font(.caption), at: CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 12))
                    }
                }
            }.allowsHitTesting(false)
            ForEach(diagram.nodes) { node in
                Text(showsText ? node.label : "").font(
                    node.fontName.map { .custom($0, size: node.fontSize) } ?? .system(size: node.fontSize)
                )
                .foregroundStyle(diagramColor(node.style.color) ?? .primary)
                .frame(width: node.width, height: node.height)
                .background {
                    DiagramShape(shape: node.shape).fill(diagramColor(node.style.fill) ?? Color(nsColor: .windowBackgroundColor))
                }
                .overlay {
                    DiagramShape(shape: node.shape).stroke(
                        selected == node.id ? Color.accentColor : (diagramColor(node.style.stroke) ?? .primary))
                }
                .offset(x: node.x, y: node.y)
                // Sem `onMove` (o mural), o nó não captura o arrasto: arrastar por ele move o grupo.
                .gesture(TapGesture().onEnded { onSelect?(node.id) }, isEnabled: onSelect != nil)
                .gesture(DragGesture().onEnded { onMove?(node.id, $0.translation) }, isEnabled: onMove != nil)
                .accessibilityLabel(node.label)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

nonisolated struct DiagramShape: Shape {
    let shape: Diagram.Shape
    func path(in rect: CGRect) -> Path {
        switch shape {
        case .rectangle: Path(roundedRect: rect, cornerRadius: 4)
        case .circle: Path(ellipseIn: rect)
        case .diamond:
            Path { path in
                path.move(to: CGPoint(x: rect.midX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
                path.closeSubpath()
            }
        }
    }
}

private func diagramColor(_ value: String?) -> Color? {
    guard let value, value.count == 7, value.first == "#", let rgb = UInt(value.dropFirst(), radix: 16) else { return nil }
    return Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
}
