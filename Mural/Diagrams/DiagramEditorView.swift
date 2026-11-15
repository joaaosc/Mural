import AppKit
import MuralDiagram
import SwiftUI

/// O editor de diagramas: um só, usado pelo painel da barra lateral e pela folha do diagrama que já está no mural. Tudo se faz
/// por aqui, sem escrever Mermaid (o texto Mermaid é só mais um jeito de entrar e sair).
struct DiagramEditorView: View {
    @Bindable var model: DiagramEditorModel
    /// Altura da prévia que rola: menor na barra lateral, maior na folha.
    var previewHeight: CGFloat = 220

    private static let families = NSFontManager.shared.availableFontFamilies

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            addRow
            preview
            zoomRow
            if let id = model.selectedID, model.selectedNode != nil {
                nodeSection(id: id)
            } else {
                Text("Toque num nó para editar o texto, a forma, as cores e a fonte.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            edgesSection
            Divider()
            layoutRow
            Divider()
            mermaidSection
        }
    }

    // MARK: Nós

    private var addRow: some View {
        HStack {
            ForEach([Diagram.Shape.rectangle, .diamond, .circle], id: \.self) { shape in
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
                onMove: { model.move($0, by: $1) },
                onResize: { model.resize($0, by: $1) }
            )
            // Folga à direita e embaixo, para o último nó e a alça continuarem ao alcance.
            .frame(width: extent.width * zoom + 80, height: extent.height * zoom + 80, alignment: .topLeading)
        }
        .frame(height: previewHeight)
        .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).stroke(.separator) }
        .accessibilityIdentifier("diagram-editor-preview")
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
                .accessibilityIdentifier("diagram-editor-node-text")
            Picker("Forma", selection: model.binding(id, \.shape, default: .rectangle)) {
                ForEach([Diagram.Shape.rectangle, .diamond, .circle], id: \.self) { Text(title(of: $0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("diagram-editor-node-shape")
            ForEach(DiagramEditorModel.ColorKind.allCases, id: \.self) { kind in
                HStack {
                    ColorPicker(
                        kind.title, selection: model.colorBinding(id, kind, fallback: kind == .fill ? .white : .primary)
                    )
                    .accessibilityIdentifier("diagram-editor-color-\(kind)")
                    if model.hasColor(id, kind) {
                        Button("Tirar cor de \(kind.title.lowercased())", systemImage: "xmark.circle") { model.clearColor(id, kind) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                    }
                }
            }
            Picker("Fonte", selection: model.fontFamilyBinding(id)) {
                Text("Sistema").tag("")
                ForEach(Self.families, id: \.self) { Text($0).tag($0) }
            }
            .accessibilityIdentifier("diagram-editor-node-font")
            Stepper(
                "Tamanho: \(Int(model.selectedNode?.fontSize ?? 14))", value: model.binding(id, \.fontSize, default: 14), in: 8...96
            )
            .accessibilityIdentifier("diagram-editor-node-font-size")
            HStack {
                TextField("Largura", value: model.binding(id, \.width, default: 160), format: .number)
                    .accessibilityIdentifier("diagram-editor-node-width")
                TextField("Altura", value: model.binding(id, \.height, default: 80), format: .number)
                    .accessibilityIdentifier("diagram-editor-node-height")
            }
        }
    }

    // MARK: Conexões

    private var edgesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Conexões").font(.headline)
            ForEach(model.diagram.edges.indices, id: \.self) { index in
                edgeRow(at: index)
            }
            if model.diagram.nodes.count >= 2 {
                HStack {
                    Picker("De", selection: $model.connectFrom) {
                        Text("Selecionado").tag(String?.none)
                        ForEach(model.diagram.nodes) { Text($0.label).tag(String?.some($0.id)) }
                    }
                    Picker("Para", selection: $model.connectTo) {
                        Text("Escolha").tag(String?.none)
                        ForEach(model.diagram.nodes) { Text($0.label).tag(String?.some($0.id)) }
                    }
                }
                Button("Ligar", systemImage: "arrow.right") { model.connect() }
                    .disabled(model.connectTo == nil || (model.connectFrom ?? model.selectedID) == nil)
                    .accessibilityIdentifier("diagram-editor-connect")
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
                Toggle("Seta", isOn: model.arrowBinding(at: index))
                    .accessibilityIdentifier("diagram-editor-edge-arrow-\(index)")
                TextField("Rótulo da conexão", text: model.edgeLabelBinding(at: index))
                    .accessibilityIdentifier("diagram-editor-edge-label-\(index)")
            }
        }
    }

    // MARK: Direção

    private var layoutRow: some View {
        HStack {
            Picker("Direção", selection: $model.layoutDirection) {
                Text("Cima para baixo").tag(Diagram.Direction.tb)
                Text("Baixo para cima").tag(Diagram.Direction.bt)
                Text("Esquerda para direita").tag(Diagram.Direction.lr)
                Text("Direita para esquerda").tag(Diagram.Direction.rl)
            }
            .accessibilityIdentifier("diagram-editor-direction")
            Button("Reorganizar") { model.reorganize() }
                .accessibilityIdentifier("diagram-editor-reorganize")
        }
    }

    // MARK: Mermaid

    private var mermaidSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mermaid").font(.headline)
            TextEditor(text: $model.source)
                .font(.system(.caption, design: .monospaced))
                .frame(height: 100)
                .accessibilityLabel("Texto Mermaid")
                .accessibilityIdentifier("diagram-editor-mermaid")
            HStack {
                Button("Aplicar") { model.applyMermaid() }
                    .accessibilityIdentifier("diagram-editor-apply")
                Button("Gerar") { model.generateMermaid() }
                    .accessibilityIdentifier("diagram-editor-generate")
                Button("Copiar Mermaid", systemImage: "doc.on.doc") { model.copyMermaid() }
                    .accessibilityIdentifier("diagram-editor-copy")
            }
            if let error = model.error {
                Text(error).foregroundStyle(.red).font(.caption)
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
    return ScrollView {
        DiagramEditorView(model: DiagramEditorModel(diagram: diagram)).padding()
    }
    .frame(width: 300, height: 700)
}
#endif
