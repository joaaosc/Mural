import AppKit
import MuralDiagram
import SwiftUI

/// O editor de diagramas: um só, usado pelo painel da barra lateral e pela folha do diagrama que já está no mural. Só o essencial
/// (nós, forma, texto e ligações), para caber na barra lateral; o texto Mermaid sai pelo "Copiar como Mermaid" do diagrama no mural.
///
/// O corpo desta view não lê `model.diagram`: cada parte que depende do diagrama é uma view-folha que lê só o que mostra
/// (`edgeRows`, `nodeLabels`, `hasSelectedNode`), então digitar o texto de um nó refaz a folha do campo e a prévia, não o resto.
struct DiagramEditorView: View {
    @Bindable var model: DiagramEditorModel
    /// Altura da prévia que rola: menor na barra lateral, maior na folha.
    var previewHeight: CGFloat = 220

    fileprivate static let shapes: [Diagram.Shape] = [.rectangle, .diamond, .circle]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            addRow
            DiagramEditorPreview(model: model, height: previewHeight)
            zoomRow
            if model.hasSelectedNode, let id = model.selectedID {
                DiagramNodeSection(model: model, id: id)
            } else {
                Text("Clique num nó para editar o texto, a forma e as ligações.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            DiagramEdgesSection(model: model)
            Divider()
            HStack {
                Button("Reorganizar") { model.reorganize() }
                    .help("Refazer as posições dos nós")
                    .accessibilityIdentifier("diagram-editor-reorganize")
                if model.canUndo {
                    Button(model.undoTitle) { model.undo() }
                        .help("Voltar ao diagrama de antes")
                        .accessibilityIdentifier("diagram-editor-undo-reorganize")
                }
            }
        }
    }

    private var addRow: some View {
        HStack {
            ForEach(Self.shapes, id: \.self) { shape in
                Button(shape.title, systemImage: shape.symbol) { model.addNode(shape) }
                    .labelStyle(.iconOnly)
                    .help(shape.addTitle)
                    .accessibilityLabel(shape.addTitle)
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
}

/// A prévia que rola: a única parte que precisa do diagrama inteiro a cada mudança.
private struct DiagramEditorPreview: View {
    let model: DiagramEditorModel
    let height: CGFloat
    @State private var scroll = ScrollPosition()

    var body: some View {
        let extent = model.diagram.extent
        let zoom = CGFloat(model.zoom)
        ScrollView([.horizontal, .vertical]) {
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
        .onChange(of: model.textFocusRequest) { revealSelected() }
        // ⌫ com a prévia em foco apaga o nó marcado; campo de texto em edição fica com o ⌫ dele, e o mural, fora da barra, com o seu.
        .focusable()
        .onDeleteCommand { model.removeSelectedNode() }
        // Sem ponteiro: setas trocam o nó marcado e ⌥+setas o movem (o foco da prévia mostra o anel do sistema).
        .onKeyPress(phases: [.down, .repeat]) { press in handleKey(press) }
        .frame(height: height)
        .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(.separator) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Prévia do diagrama")
        .accessibilityIdentifier("diagram-editor-preview")
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        let step = DiagramEditorModel.keyboardStep
        let delta: CGSize
        switch press.key {
        case .upArrow: delta = CGSize(width: 0, height: -step)
        case .downArrow: delta = CGSize(width: 0, height: step)
        case .leftArrow: delta = CGSize(width: -step, height: 0)
        case .rightArrow: delta = CGSize(width: step, height: 0)
        default: return .ignored
        }
        if press.modifiers == .option, let id = model.selectedID {
            model.move(id, by: delta)
        } else if press.modifiers.isEmpty {
            model.selectNeighbor(delta.width + delta.height > 0 ? 1 : -1)
        } else {
            return .ignored
        }
        return .handled
    }

    /// Rola até o nó selecionado se ele ficou fora da área visível (nó novo ou editado).
    private func revealSelected() {
        guard let node = model.selectedNode else { return }
        let rect = CGRect(x: node.x, y: node.y, width: node.width, height: node.height)
        guard !model.visibleRect.insetBy(dx: -1, dy: -1).contains(rect) else { return }
        let zoom = CGFloat(model.zoom)
        scroll.scrollTo(point: CGPoint(x: max(0, node.x * zoom - 16), y: max(0, node.y * zoom - 16)))
    }
}

/// O nó selecionado: texto, forma e "Ligar a…". O `@FocusState` mora aqui, na mesma view do `TextField`.
private struct DiagramNodeSection: View {
    let model: DiagramEditorModel
    let id: String
    @FocusState private var textFocused: Bool
    @State private var selection: TextSelection?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nó selecionado").font(.headline)
            TextField("Texto", text: model.binding(id, \.label, default: ""), selection: $selection)
                .focused($textFocused)
                // Return conclui o texto; sem isto, na folha ele acionava "Salvar" e fechava tudo.
                .onKeyPress(.return) {
                    textFocused = false
                    return .handled
                }
                .accessibilityIdentifier("diagram-editor-node-text")
            // Só os ícones, para caber na barra lateral; os nomes ficam no rótulo de cada segmento, para a leitura de tela.
            Picker("Forma", selection: model.binding(id, \.shape, default: .rectangle)) {
                ForEach(DiagramEditorView.shapes, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .labelsHidden()
            .accessibilityIdentifier("diagram-editor-node-shape")
            DiagramConnectMenu(model: model, id: id)
        }
        // Pedido de foco (nó novo, duplo clique). Foco pedido durante a animação não pega: pede-se depois que ela assenta.
        // `textFocusHandled` evita que a seção, ao reaparecer por um simples clique, roube o foco de um pedido antigo.
        .task(id: model.textFocusRequest) {
            let request = model.textFocusRequest
            guard request != model.textFocusHandled else { return }
            model.textFocusHandled = request
            // `try`: se o pedido foi trocado ou a seção saiu da tela, a tarefa é cancelada e nada mais acontece.
            do {
                try await Task.sleep(for: .milliseconds(350))
                // Quem já está digitando em outro campo (rótulo de conexão, nota) não perde o foco.
                if !textFocused, NSApp.keyWindow?.firstResponder is NSText { return }
                textFocused = true
                try await Task.sleep(for: .milliseconds(50))
            } catch { return }
            guard request == model.textFocusRequest, textFocused else { return }
            // Seleção do próprio campo, não ação global: não alcança outra janela nem outro campo.
            let text = model.selectedNode?.label ?? ""
            selection = TextSelection(range: text.startIndex..<text.endIndex)
        }
    }
}

/// Liga o nó selecionado a outro. O nó que já recebe uma ligação dele fica desligado no menu: ligar de novo não faria nada.
private struct DiagramConnectMenu: View {
    let model: DiagramEditorModel
    let id: String

    var body: some View {
        Menu("Ligar a…", systemImage: "arrow.right") {
            ForEach(model.nodeLabels.filter { $0.id != id }) { node in
                Button(node.label.isEmpty ? node.id : node.label) { model.connect(to: node.id) }
                    .disabled(model.edgeRows.contains { $0.sourceID == id && $0.targetID == node.id })
            }
        }
        .disabled(model.nodeLabels.count < 2)
        .accessibilityIdentifier("diagram-editor-connect")
    }
}

private struct DiagramEdgesSection: View {
    let model: DiagramEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Conexões").font(.headline)
            if model.edgeRows.isEmpty {
                Text("Escolha um nó e use “Ligar a…”.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.edgeRows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(row.sourceName) → \(row.targetName)").lineLimit(1)
                        Spacer()
                        Button("Desligar \(row.sourceName) de \(row.targetName)", systemImage: "link.badge.minus") {
                            model.removeEdge(row.id)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("diagram-editor-edge-remove-\(row.index)")
                    }
                    TextField("Rótulo da conexão", text: model.edgeLabelBinding(row.id))
                        .accessibilityLabel("Rótulo da conexão de \(row.sourceName) para \(row.targetName)")
                        .accessibilityIdentifier("diagram-editor-edge-label-\(row.index)")
                }
            }
        }
    }
}

extension Diagram.Shape {
    /// "Adicionar retângulo": a frase inteira do botão de cada forma.
    fileprivate var addTitle: String {
        switch self {
        case .rectangle: String(localized: "Adicionar retângulo", comment: "Botão do editor de diagramas")
        case .diamond: String(localized: "Adicionar losango", comment: "Botão do editor de diagramas")
        case .circle: String(localized: "Adicionar círculo", comment: "Botão do editor de diagramas")
        }
    }

    fileprivate var symbol: String {
        switch self {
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
