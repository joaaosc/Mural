import MuralDiagram
import MuralKit
import SwiftUI

extension BoardDiagram {
    /// A caixa que o diagrama ocupa no mural, em pontos: o canto dos nós mais distantes, com um mínimo.
    var drawnSize: CGSize {
        CGSize(width: max(160, diagram.extent.width), height: max(80, diagram.extent.height))
    }
}

/// O diagrama no mural. Arrastar por qualquer ponto (nós inclusos) move o grupo; a alça do canto o redimensiona, com a fonte
/// acompanhando, e as duas coisas aparecem enquanto o gesto dura.
struct DiagramCanvasItem: View {
    let item: BoardDiagram
    /// O espaço nomeado do mural, em pontos do mural sem o zoom. Os arrastos medem nele: no espaço da própria alça, que anda com o
    /// quadro que ela faz crescer, a medida encolhia a cada quadro (metade da velocidade, tremor e salto ao soltar).
    let coordinateSpace: String
    let onUpdate: ((BoardDiagram, DiagramChange) -> Void)?
    let onDelete: ((UUID) -> Void)?
    var onDuplicate: ((BoardDiagram) -> Void)? = nil
    var isSelected = false
    var onSelect: ((UUID) -> Void)? = nil
    @State private var editing = false
    @GestureState private var translation = CGSize.zero
    @GestureState private var resizing = CGSize.zero

    private var canEdit: Bool { onUpdate != nil }

    /// O diagrama como aparece agora: o do arquivo, ou o escalado pela alça durante o arrasto.
    private var shown: Diagram {
        guard resizing != .zero else { return item.diagram }
        let size = item.drawnSize
        return item.diagram.scaled(x: (size.width + resizing.width) / size.width, y: (size.height + resizing.height) / size.height)
    }

    private var accessibilityText: String {
        let labels = item.diagram.nodes.map(\.label).filter { !$0.isEmpty }
        return labels.isEmpty ? "Diagrama" : "Diagrama: " + labels.joined(separator: ", ")
    }

    /// Escala o diagrama (alça e ações de acessibilidade); a fonte acompanha. Sem efeito se passaria dos tetos.
    private func resize(scaleX: Double, scaleY: Double, announces: Bool = false) {
        guard let onUpdate else { return }
        let scaled = item.diagram.scaled(x: scaleX, y: scaleY)
        guard scaled != item.diagram else { return }
        var changed = item
        changed.diagram = scaled
        onUpdate(changed, .resize)
        if announces { AccessibilityNotification.Announcement("Diagrama redimensionado").post() }
    }

    var body: some View {
        let live = shown
        DiagramPreview(diagram: live)
            .frame(width: max(160, live.extent.width), height: max(80, live.extent.height), alignment: .topLeading)
            // A alça fica antes do deslocamento: ela anda junto com o diagrama enquanto ele é arrastado.
            .overlay(alignment: .bottomTrailing) {
                if canEdit { resizeHandle }
            }
            .offset(translation)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(coordinateSpace: .named(coordinateSpace))
                    .updating($translation) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        guard let onUpdate else { return }
                        var changed = item
                        changed.position = BoardPoint(
                            x: item.position.x + value.translation.width, y: item.position.y + value.translation.height)
                        onUpdate(changed, .move)
                    }
            )
            .onTapGesture(count: 2) { if canEdit { editing = true } }
            .onTapGesture { onSelect?(item.id) }
            .overlay { if isSelected { Rectangle().stroke(Color.accentColor, lineWidth: 2).allowsHitTesting(false) } }
            .contextMenu {
                if canEdit { Button("Editar Diagrama") { editing = true } }
                if let onDuplicate { Button("Duplicar Diagrama") { onDuplicate(item) } }
                if let onDelete { Button("Apagar Diagrama", role: .destructive) { onDelete(item.id) } }
            }
            // Um elemento só, com o texto dos nós no rótulo (o valor de elemento que não é controle não chega ao XCUITest).
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityIdentifier("diagram-\(item.id.uuidString)")
            .accessibilityAction(named: "Editar diagrama") { if canEdit { editing = true } }
            .accessibilityAction(named: "Aumentar diagrama") { resize(scaleX: 1.25, scaleY: 1.25, announces: true) }
            .accessibilityAction(named: "Diminuir diagrama") { resize(scaleX: 0.8, scaleY: 0.8, announces: true) }
            .accessibilityAction(named: "Apagar diagrama") { onDelete?(item.id) }
            .sheet(isPresented: $editing) { DiagramEditorSheet(item: item, onSave: saveEdit) }
    }

    /// Sem `onUpdate` o mural deixou de aceitar edição com a folha aberta (ficou só leitura): a folha fica aberta e avisa.
    // shortcut: `onUpdate` não devolve se o mural gravou; a recusa do modelo com ele presente (diagrama apagado em outro Mac)
    // ainda fecha a folha. Trocar o tipo para devolver `Bool` quando `BoardCanvasView` e `RootView` puderem mudar.
    private func saveEdit(_ saved: BoardDiagram) -> Bool {
        guard let onUpdate else { return false }
        onUpdate(saved, .edit)
        return true
    }

    private var resizeHandle: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .padding(6).background(.regularMaterial, in: Circle())
            .gesture(
                DragGesture(coordinateSpace: .named(coordinateSpace))
                    .updating($resizing) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        let size = item.drawnSize
                        resize(
                            scaleX: (size.width + value.translation.width) / size.width,
                            scaleY: (size.height + value.translation.height) / size.height)
                    }
            )
            .accessibilityLabel("Redimensionar diagrama")
    }
}
