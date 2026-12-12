import AppKit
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
    /// Abre a folha de edição, que mora no mural (`DiagramEditSheetHost`) para sobreviver a este item.
    var onEdit: ((BoardDiagram) -> Void)? = nil
    var isSelected = false
    var onSelect: ((UUID) -> Void)? = nil
    /// Zoom do mural: a alça desfaz a ampliação e fica do mesmo tamanho na tela, como a dos post-its e das fotos.
    var zoom: CGFloat = 1
    @GestureState private var translation = CGSize.zero
    @GestureState private var resizing = CGSize.zero

    private var canEdit: Bool { onUpdate != nil }

    /// O diagrama como aparece agora: o do arquivo, ou o escalado pela alça durante o arrasto.
    private var shown: Diagram {
        guard resizing != .zero else { return item.diagram }
        let scale = cornerScale(for: resizing)
        return item.diagram.scaled(x: scale, y: scale)
    }

    /// Um fator só para o arrasto da alça, como numa imagem: o canto do conteúdo anda com o ponteiro e o texto não se
    /// redistribui. Mostrar e gravar usam a mesma conta, então o tamanho ao soltar é o do último quadro.
    private func cornerScale(for drag: CGSize) -> Double {
        let extent = item.diagram.extent
        return Diagram.cornerScale(dragX: drag.width, dragY: drag.height, width: extent.width, height: extent.height)
    }

    /// A marcação vai no rótulo: o valor e os traços de um elemento que não é controle não chegam ao XCUITest.
    private var accessibilityText: String {
        let labels = item.diagram.nodes.map(\.label).filter { !$0.isEmpty }
        let names = Dictionary(item.diagram.nodes.map { ($0.id, $0.label) }, uniquingKeysWith: { first, _ in first })
        // As ligações entram no rótulo ("A para B"): só os nós não dizem como o diagrama se conecta.
        let links = item.diagram.edges.compactMap { edge -> String? in
            guard let from = names[edge.source], let to = names[edge.target], !from.isEmpty, !to.isEmpty else { return nil }
            return String(
                localized: "\(from) para \(to)", comment: "Fala de uma ligação do diagrama. Os valores são os textos dos dois nós.")
        }
        // Frases inteiras (marcado ou não, com ou sem ligações): o idioma decide a ordem e a pontuação.
        let nodeList = labels.joined(separator: ", ")
        let linkList = links.joined(separator: ", ")
        switch (isSelected, labels.isEmpty, links.isEmpty) {
        case (false, true, _): return String(localized: "Diagrama", comment: "Rótulo falado de um diagrama vazio no mural")
        case (true, true, _): return String(localized: "Diagrama marcado", comment: "Rótulo falado de um diagrama vazio e marcado no mural")
        case (false, false, true):
            return String(
                localized: "Diagrama: \(nodeList)",
                comment: "Rótulo falado do diagrama no mural sem ligações. Valor: lista dos textos dos nós.")
        case (true, false, true):
            return String(
                localized: "Diagrama marcado: \(nodeList)",
                comment: "Rótulo falado do diagrama marcado no mural sem ligações. Valor: lista dos textos dos nós.")
        case (false, false, false):
            return String(
                localized: "Diagrama: \(nodeList). Ligações: \(linkList)",
                comment: "Rótulo falado do diagrama no mural. Valores: lista dos textos dos nós e lista das ligações.")
        case (true, false, false):
            return String(
                localized: "Diagrama marcado: \(nodeList). Ligações: \(linkList)",
                comment: "Rótulo falado do diagrama marcado no mural. Valores: lista dos textos dos nós e lista das ligações.")
        }
    }

    /// Escala o diagrama por igual (alça e ações de acessibilidade); a fonte acompanha. Sem efeito se passaria dos tetos.
    private func resize(by factor: Double, announces: Bool = false) {
        guard let onUpdate else { return }
        let scaled = item.diagram.scaled(x: factor, y: factor)
        guard scaled != item.diagram else { return }
        var changed = item
        changed.diagram = scaled
        onUpdate(changed, .resize)
        if announces {
            AccessibilityNotification.Announcement(
                String(localized: "Diagrama redimensionado", comment: "Aviso falado depois de mudar o tamanho do diagrama")
            ).post()
        }
    }

    /// Move o diagrama por `delta` pontos do mural: o fim do arrasto e as ações de acessibilidade gravam pelo mesmo caminho, com o
    /// nome "Mover Diagrama" no desfazer. Sem `onUpdate` (mural só leitura) não faz nada.
    func nudge(by delta: CGSize) {
        guard let onUpdate else { return }
        var changed = item
        changed.position = BoardPoint(x: item.position.x + delta.width, y: item.position.y + delta.height)
        onUpdate(changed, .move)
    }

    var body: some View {
        let live = shown
        let extent = live.extent
        DiagramPreview(diagram: live)
            // A alça fica no canto do conteúdo escalado, e não no do quadro mínimo: assim segue o ponteiro também num diagrama
            // pequeno. Ela vem antes do deslocamento: anda junto com o diagrama enquanto ele é arrastado.
            .frame(width: extent.width, height: extent.height, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) {
                if canEdit { resizeHandle }
            }
            // O mínimo de 160 × 80 continua como área de clique.
            .frame(width: max(160, extent.width), height: max(80, extent.height), alignment: .topLeading)
            // Antes do deslocamento, como a alça: a marcação anda junto com o diagrama arrastado.
            .overlay { if isSelected { Rectangle().stroke(Color.accentColor, lineWidth: 2).allowsHitTesting(false) } }
            .offset(translation)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(coordinateSpace: .named(coordinateSpace))
                    .updating($translation) { value, state, _ in state = value.translation }
                    .onEnded { value in nudge(by: value.translation) }
            )
            .onTapGesture(count: 2) { edit() }
            .onTapGesture { onSelect?(item.id) }
            .contextMenu {
                if canEdit { Button("Editar Diagrama") { edit() } }
                // Copiar não edita: fica também no mural só leitura, onde as outras ações somem.
                Button("Copiar como Mermaid") { Self.copyMermaid(of: item.diagram) }
                if let onDuplicate { Button("Duplicar Diagrama") { onDuplicate(item) } }
                if let onDelete { Button("Apagar Diagrama", role: .destructive) { onDelete(item.id) } }
            }
            // Um elemento só, com o texto dos nós no rótulo (o valor de elemento que não é controle não chega ao XCUITest).
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityIdentifier("diagram-\(item.id.uuidString)")
            .modifier(
                DiagramCanvasActions(
                    canEdit: canEdit, canDelete: onDelete != nil, edit: edit,
                    grow: { resize(by: $0, announces: true) }, delete: { onDelete?(item.id) })
            )
            // Sem arrasto: as mesmas quatro ações de mover dos cartões (só com permissão de edição).
            .nudgeActions(canEdit ? { nudge(by: $0) } : nil)
            .accessibilityAction(named: "Copiar como Mermaid") { Self.copyMermaid(of: item.diagram) }
    }

    /// O texto Mermaid do diagrama na área de transferência. A conversão relê o texto para conferir: num diagrama nos tetos passa
    /// de meio segundo, então roda fora da linha principal. O que não cabe em Mermaid sem perder informação dá o aviso sonoro.
    @discardableResult
    static func copyMermaid(of diagram: Diagram, to pasteboard: NSPasteboard = .general) -> Task<Void, Never> {
        copyTask?.cancel()
        let task = Task(priority: .userInitiated) {
            let text = await exportMermaid(diagram)
            guard !Task.isCancelled else { return }
            guard let text else { return NSSound.beep() }
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        }
        copyTask = task
        return task
    }

    @concurrent
    private static func exportMermaid(_ diagram: Diagram) async -> String? {
        try? Mermaid.export(diagram)
    }

    /// A cópia em andamento, de qualquer diagrama: a nova a cancela, senão a de um diagrama grande, que converte mais devagar,
    /// gravaria por cima da cópia feita depois.
    private static var copyTask: Task<Void, Never>?

    private func edit() {
        if canEdit { onEdit?(item) }
    }

    private var resizeHandle: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .padding(6).roundCardButtonBackground()
            .scaleEffect(1 / max(zoom, 0.01), anchor: .bottomTrailing)
            .gesture(
                DragGesture(coordinateSpace: .named(coordinateSpace))
                    .updating($resizing) { value, state, _ in state = value.translation }
                    .onEnded { value in resize(by: cornerScale(for: value.translation)) }
            )
            .accessibilityLabel("Redimensionar diagrama")
    }
}

private struct DiagramCanvasActions: ViewModifier {
    let canEdit: Bool
    let canDelete: Bool
    let edit: () -> Void
    let grow: (Double) -> Void
    let delete: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if canEdit {
            if canDelete {
                editable(content).accessibilityAction(named: "Apagar diagrama", delete)
            } else {
                editable(content)
            }
        } else if canDelete {
            content.accessibilityAction(named: "Apagar diagrama", delete)
        } else {
            content
        }
    }

    private func editable(_ content: Content) -> some View {
        content
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, edit)
            .accessibilityAction(named: "Editar diagrama", edit)
            .accessibilityAction(named: "Aumentar diagrama") { grow(1.25) }
            .accessibilityAction(named: "Diminuir diagrama") { grow(0.8) }
    }
}
