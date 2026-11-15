import MuralDiagram
import MuralKit
import SwiftUI

extension BoardDiagram {
    /// A caixa que o diagrama ocupa no mural, em pontos: o canto dos nós mais distantes, com um mínimo.
    var drawnSize: CGSize {
        CGSize(
            width: max(160, diagram.nodes.map { $0.x + $0.width }.max() ?? 160),
            height: max(80, diagram.nodes.map { $0.y + $0.height }.max() ?? 80))
    }
}

struct DiagramCanvasItem: View {
    let item: BoardDiagram
    let onUpdate: ((BoardDiagram, DiagramChange) -> Void)?
    let onDelete: ((UUID) -> Void)?
    @State private var editing = false
    @GestureState private var translation = CGSize.zero

    private var size: CGSize { item.drawnSize }

    private var accessibilityText: String {
        let labels = item.diagram.nodes.map(\.label).filter { !$0.isEmpty }
        return labels.isEmpty ? "Diagrama" : "Diagrama: " + labels.joined(separator: ", ")
    }

    /// Escala posições e tamanhos dos nós; usada pela alça e pelas ações de acessibilidade. Fatores abaixo de 0,2 são limitados.
    private func resize(scaleX: Double, scaleY: Double, announces: Bool = false) {
        guard let onUpdate else { return }
        var changed = item
        let sx = max(0.2, scaleX)
        let sy = max(0.2, scaleY)
        for index in changed.diagram.nodes.indices {
            changed.diagram.nodes[index].x *= sx
            changed.diagram.nodes[index].y *= sy
            changed.diagram.nodes[index].width *= sx
            changed.diagram.nodes[index].height *= sy
        }
        guard changed.isValid else { return }
        onUpdate(changed, .resize)
        if announces { AccessibilityNotification.Announcement("Diagrama redimensionado").post() }
    }

    var body: some View {
        DiagramPreview(diagram: item.diagram)
            .frame(width: size.width, height: size.height)
            .offset(translation)
            .overlay(alignment: .bottomTrailing) {
                if onUpdate != nil {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .padding(6).background(.regularMaterial, in: Circle())
                        .gesture(
                            DragGesture().onEnded { value in
                                resize(
                                    scaleX: (size.width + value.translation.width) / size.width,
                                    scaleY: (size.height + value.translation.height) / size.height)
                            }
                        )
                        .accessibilityLabel("Redimensionar diagrama")
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture().updating($translation) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        guard onUpdate != nil else { return }
                        var changed = item
                        changed.position = BoardPoint(
                            x: item.position.x + value.translation.width, y: item.position.y + value.translation.height)
                        onUpdate?(changed, .move)
                    }
            )
            .onTapGesture(count: 2) { if onUpdate != nil { editing = true } }
            .contextMenu {
                if onUpdate != nil { Button("Editar Diagrama") { editing = true } }
                if let onDelete { Button("Apagar Diagrama", role: .destructive) { onDelete(item.id) } }
            }
            // Um elemento só, com o texto dos nós no rótulo (o valor de elemento que não é controle não chega ao XCUITest).
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityIdentifier("diagram-\(item.id.uuidString)")
            .accessibilityAction(named: "Aumentar diagrama") { resize(scaleX: 1.25, scaleY: 1.25, announces: true) }
            .accessibilityAction(named: "Diminuir diagrama") { resize(scaleX: 0.8, scaleY: 0.8, announces: true) }
            .accessibilityAction(named: "Apagar diagrama") { onDelete?(item.id) }
            .sheet(isPresented: $editing) { DiagramEditor(item: item) { onUpdate?($0, .edit) } }
    }
}

struct DiagramEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: BoardDiagram
    @State private var selected: String?
    @State private var source = ""
    @State private var error: String?
    @State private var target = ""
    let onSave: (BoardDiagram) -> Void

    init(item: BoardDiagram, onSave: @escaping (BoardDiagram) -> Void) {
        _item = State(initialValue: item)
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading) {
            Text("Editar Diagrama").font(.headline)
            HStack(alignment: .top) {
                List(selection: $selected) {
                    ForEach(item.diagram.nodes) { node in Text(node.label).tag(node.id) }
                }.frame(width: 180)
                if let index = item.diagram.nodes.firstIndex(where: { $0.id == selected }) {
                    Form {
                        TextField("Texto", text: $item.diagram.nodes[index].label)
                        TextField(
                            "Fonte",
                            text: Binding(
                                get: { item.diagram.nodes[index].fontName ?? "" },
                                set: { item.diagram.nodes[index].fontName = $0.isEmpty ? nil : $0 }))
                        TextField("X", value: $item.diagram.nodes[index].x, format: .number)
                        TextField("Y", value: $item.diagram.nodes[index].y, format: .number)
                        TextField("Largura", value: $item.diagram.nodes[index].width, format: .number)
                        TextField("Altura", value: $item.diagram.nodes[index].height, format: .number)
                        TextField("Tamanho da fonte", value: $item.diagram.nodes[index].fontSize, format: .number)
                        Picker("Conectar a", selection: $target) {
                            Text("Selecione").tag("")
                            ForEach(item.diagram.nodes.filter { $0.id != selected }) { node in Text(node.label).tag(node.id) }
                        }
                        Button("Conectar") {
                            if !target.isEmpty {
                                item.diagram.edges.append(.init(source: item.diagram.nodes[index].id, target: target))
                                target = ""
                            }
                        }.disabled(target.isEmpty)
                    }
                }
            }
            DiagramPreview(
                diagram: item.diagram, selected: selected, onSelect: { selected = $0 },
                onMove: { id, delta in
                    guard let index = item.diagram.nodes.firstIndex(where: { $0.id == id }) else { return }
                    item.diagram.nodes[index].x += delta.width
                    item.diagram.nodes[index].y += delta.height
                }
            ).frame(height: 160).clipped()
            TextEditor(text: $source).font(.system(.body, design: .monospaced)).frame(height: 120)
            HStack {
                Button("Gerar Mermaid") {
                    do {
                        source = try Mermaid.export(item.diagram)
                        error = nil
                    } catch { self.error = error.localizedDescription }
                }
                Button("Aplicar Mermaid") {
                    do {
                        var draft = try DiagramDraft(diagram: item.diagram)
                        draft.source = source
                        if draft.apply() {
                            item.diagram = draft.diagram
                            error = nil
                        } else {
                            error = draft.error?.errorDescription
                        }
                    } catch { self.error = error.localizedDescription }
                }
                if let error { Text(error).foregroundStyle(.red) }
                Spacer()
                Button("Cancelar") { dismiss() }
                Button("Salvar") {
                    onSave(item)
                    dismiss()
                }.disabled(!item.isValid)
            }
        }.padding().frame(minWidth: 600, minHeight: 450)
    }
}
