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

/// O painel da barra lateral: o editor de diagramas e as duas formas de pôr o resultado no mural.
struct DiagramPanel: View {
    let tabs: MuralTabs

    private var model: DiagramEditorModel { tabs.diagramEditor }
    private var session: BoardWindowSession? { tabs.selected?.session }
    private var canInsert: Bool { model.hasNodes && model.isValid && session?.canDraw == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Diagramas").font(.headline)
                    Spacer()
                    // Recomeçar sem tirar nó a nó; "Desfazer" do editor traz o rascunho de volta.
                    Button("Novo Diagrama", systemImage: "plus") { model.startOver() }
                        .disabled(!model.hasNodes)
                        .accessibilityIdentifier("diagram-editor-new")
                }
                if let count = session?.model?.unreadableDiagramCount, count > 0 {
                    UnreadableDiagramsNotice(count: count, onDiscard: discardUnreadableDiagrams)
                }
                DiagramEditorView(model: model)
                Divider()
                Button("Inserir no Mural", systemImage: "square.and.arrow.down") { insert() }
                    .disabled(!canInsert)
                    .accessibilityIdentifier("diagram-editor-insert")
                dragSource
            }.padding(18)
        }
    }

    /// Só dá para arrastar o que daria para inserir: esmaecer sem tirar o arrasto deixava soltar um diagrama vazio no mural.
    @ViewBuilder
    private var dragSource: some View {
        let label = Label("Arrastar para o mural", systemImage: "hand.draw")
            .padding(8).background(.regularMaterial, in: .rect(cornerRadius: 8))
            .accessibilityIdentifier("diagram-editor-drag")
        if canInsert {
            label.draggable(DiagramTransfer(diagram: model.finalDiagram))
        } else {
            label.opacity(0.4)
        }
    }

    private func discardUnreadableDiagrams() -> Bool {
        session?.discardUnreadableDiagrams() ?? false
    }

    /// Põe o diagrama no centro da área visível, como os cartões novos.
    private func insert() {
        guard let session, let anchor = session.visibleBoardAnchor else { return }
        let diagram = model.finalDiagram
        let size = diagram.extent
        let position = BoardPoint(x: anchor.x - size.width / 2, y: anchor.y - size.height / 2)
        _ = session.addDiagram(diagram, at: position)
    }
}
