import AppKit
import MuralDiagram
import SwiftUI

/// O editor de diagramas: um só, usado pelo painel da barra lateral e pela folha do diagrama que já está no mural. Só o essencial
/// (nós, forma, texto e ligações), para caber na barra lateral; o texto Mermaid sai pelo "Copiar como Mermaid" do diagrama no mural.
struct DiagramEditorView: View {
    @Bindable var model: DiagramEditorModel
    /// Altura da prévia que rola: menor na barra lateral, maior na folha.
    var previewHeight: CGFloat = 220

    @FocusState private var textFocused: Bool
    @State private var scroll = ScrollPosition()

    private static let shapes: [Diagram.Shape] = [.rectangle, .diamond, .circle]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            addRow
            preview
            zoomRow
            if let id = model.selectedID, model.selectedNode != nil {
                nodeSection(id: id)
            } else {
                Text("Clique num nó para editar o texto, a forma e as ligações.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            edgesSection
            Divider()
            Button("Reorganizar") { model.reorganize() }
                .help("Refazer as posições dos nós")
                .accessibilityIdentifier("diagram-editor-reorganize")
        }
        // Foco pedido durante a animação (barra lateral, folha) não pega: pede-se depois que ela assenta.
        .onChange(of: model.textFocusRequest) {
            revealSelected()
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                textFocused = true
                try? await Task.sleep(for: .milliseconds(50))
                NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
            }
        }
    }

    // MARK: Nós

    private var addRow: some View {
        HStack {
            ForEach(Self.shapes, id: \.self) { shape in
                Button(title(of: shape), systemImage: symbol(of: shape)) { model.addNode(shape) }
                    .labelStyle(.iconOnly)
                    .help("Adicionar \(title(of: shape).lowercased())")
                    .accessibilityIdentifier("diagram-editor-add-\(shape.rawValue)")
            }
            Spacer()
            Button("Remover nó", systemImage: "trash", role: .destructive) { model.removeSelectedNode() }
                .labelStyle(.iconOnly)
                .help("Remover o nó selecionado")
                .disabled(model.selectedID == nil)
                .accessibilityIdentifier("diagram-editor-remove-node")
        }
    }

    private var preview: some View {
        let extent = model.diagram.extent
        let zoom = CGFloat(model.zoom)
        return ScrollView([.horizontal, .vertical]) {
            DiagramPreview(
                diagram: model.diagram, scale: zoom, selected: model.selectedID,
                onSelect: { model.selectedID = $0 },
                onClear: { model.selectedID = nil },
                onEdit: { model.edit($0) },
                onMove: { model.move($0, by: $1) },
                onResize: { model.resize($0, by: $1) }
            )
            // Folga à direita e embaixo, para o último nó e a alça continuarem ao alcance.
            .frame(width: extent.width * zoom + 80, height: extent.height * zoom + 80, alignment: .topLeading)
            // E uma folga em volta: o traço de um nó encostado na borda não é cortado pela rolagem.
            .padding(8)
        }
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: CGRect.self) {
            CGRect(origin: $0.contentOffset, size: $0.containerSize)
        } action: { _, visible in
            // Em pontos do diagrama: tira a folga de 8 pt da prévia e o zoom.
            let zoom = CGFloat(model.zoom)
            model.visibleRect = CGRect(
                x: (visible.minX - 8) / zoom, y: (visible.minY - 8) / zoom, width: visible.width / zoom, height: visible.height / zoom)
        }
        .frame(height: previewHeight)
        .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).stroke(.separator) }
        .accessibilityIdentifier("diagram-editor-preview")
    }

    /// Rola até o nó selecionado se ele ficou fora da área visível (nó novo ou editado).
    private func revealSelected() {
        guard let node = model.selectedNode else { return }
        let rect = CGRect(x: node.x, y: node.y, width: node.width, height: node.height)
        guard !model.visibleRect.insetBy(dx: -1, dy: -1).contains(rect) else { return }
        let zoom = CGFloat(model.zoom)
        scroll.scrollTo(point: CGPoint(x: max(0, node.x * zoom - 16), y: max(0, node.y * zoom - 16)))
    }

    private var zoomRow: some View {
        HStack {
            Image(systemName: "minus.magnifyingglass").accessibilityHidden(true)
            Slider(value: $model.zoom, in: 0.3...2)
                .accessibilityLabel("Zoom da prévia")
                .accessibilityIdentifier("diagram-editor-zoom")
            Image(systemName: "plus.magnifyingglass").accessibilityHidden(true)
        }
        .font(.caption)
    }

    private func nodeSection(id: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nó selecionado").font(.headline)
            TextField("Texto", text: model.binding(id, \.label, default: ""))
                .focused($textFocused)
                // Return conclui o texto; sem isto, na folha ele acionava "Salvar" e fechava tudo.
                .onKeyPress(.return) {
                    textFocused = false
                    return .handled
                }
                .accessibilityIdentifier("diagram-editor-node-text")
            // Só os ícones, para caber na barra lateral; os nomes ficam no rótulo de cada segmento, para a leitura de tela.
            Picker("Forma", selection: model.binding(id, \.shape, default: .rectangle)) {
                ForEach(Self.shapes, id: \.self) { Label(title(of: $0), systemImage: symbol(of: $0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .labelsHidden()
            .accessibilityIdentifier("diagram-editor-node-shape")
            connectMenu(from: id)
        }
    }

    /// Liga o nó selecionado a outro. O nó que já recebe uma ligação dele fica desligado no menu: ligar de novo não faria nada.
    private func connectMenu(from id: String) -> some View {
        Menu("Ligar a…", systemImage: "arrow.right") {
            ForEach(model.diagram.nodes.filter { $0.id != id }) { node in
                Button(node.label.isEmpty ? node.id : node.label) { model.connect(to: node.id) }
                    .disabled(model.diagram.edges.contains { $0.source == id && $0.target == node.id })
            }
        }
        .disabled(model.diagram.nodes.count < 2)
        .accessibilityIdentifier("diagram-editor-connect")
    }

    // MARK: Conexões

    private var edgesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Conexões").font(.headline)
            if model.diagram.edges.isEmpty {
                Text("Escolha um nó e use “Ligar a…”.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.diagram.edges.indices, id: \.self) { index in
                edgeRow(at: index)
            }
        }
    }

    @ViewBuilder
    private func edgeRow(at index: Int) -> some View {
        if model.diagram.edges.indices.contains(index) {
            let edge = model.diagram.edges[index]
            let source = model.diagram.node(id: edge.source)?.label ?? edge.source
            let target = model.diagram.node(id: edge.target)?.label ?? edge.target
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(source) → \(target)").lineLimit(1)
                    Spacer()
                    Button("Desligar \(source) de \(target)", systemImage: "link.badge.minus") { model.removeEdge(at: index) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("diagram-editor-edge-remove-\(index)")
                }
                TextField("Rótulo da conexão", text: model.edgeLabelBinding(at: index))
                    .accessibilityIdentifier("diagram-editor-edge-label-\(index)")
            }
        }
    }

    // MARK: Nomes

    private func title(of shape: Diagram.Shape) -> String {
        switch shape {
        case .rectangle: "Retângulo"
        case .diamond: "Losango"
        case .circle: "Círculo"
        }
    }

    private func symbol(of shape: Diagram.Shape) -> String {
        switch shape {
        case .rectangle: "rectangle"
        case .diamond: "diamond"
        case .circle: "circle"
        }
    }
}

#if DEBUG
#Preview("Editor de diagramas") {
    var diagram = Diagram()
    diagram.addNode(shape: .rectangle, label: "Início")
    diagram.addNode(shape: .diamond, label: "Decisão")
    diagram.connect(from: "n1", to: "n2")
    let model = DiagramEditorModel(diagram: diagram)
    model.selectedID = "n1"
    return ScrollView {
        DiagramEditorView(model: model).padding(18)
    }
    .frame(width: 280, height: 700)
}
#endif
