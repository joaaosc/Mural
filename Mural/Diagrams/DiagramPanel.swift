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

/// Por que "Inserir" e "Arrastar" estão apagados (ou `ready`), no molde do `InkPanelAvailability`.
nonisolated enum DiagramInsertAvailability: Equatable {
    case ready
    case noBoard
    case unavailable
    case empty
    case invalid

    init(hasSelectedTab: Bool, showsGallery: Bool, canDraw: Bool, hasNodes: Bool, isValid: Bool) {
        if !hasSelectedTab || showsGallery {
            self = .noBoard
        } else if !canDraw {
            self = .unavailable
        } else if !hasNodes {
            self = .empty
        } else {
            self = isValid ? .ready : .invalid
        }
    }

    var message: String? {
        switch self {
        case .ready: nil
        case .noBoard:
            String(localized: "Abra um mural para inserir o diagrama.", comment: "Motivo de o botão Inserir no Mural estar desligado")
        case .unavailable:
            String(
                localized: "O diagrama entra no mural, fora de pastas e páginas, e só com permissão de edição.",
                comment: "Motivo de o botão Inserir no Mural estar desligado")
        case .empty:
            String(localized: "Adicione um nó para inserir o diagrama.", comment: "Motivo de o botão Inserir no Mural estar desligado")
        case .invalid:
            String(localized: "O diagrama passa dos limites do mural.", comment: "Motivo de o botão Inserir no Mural estar desligado")
        }
    }
}

/// O painel da barra lateral: o editor de diagramas e as duas formas de pôr o resultado no mural.
struct DiagramPanel: View {
    let tabs: MuralTabs

    private var model: DiagramEditorModel { tabs.diagramEditor }
    private var session: BoardWindowSession? { tabs.selected?.session }
    @State private var insertError: String?
    private var availability: DiagramInsertAvailability {
        DiagramInsertAvailability(
            hasSelectedTab: session != nil, showsGallery: tabs.showsGallery, canDraw: session?.canDraw ?? false,
            hasNodes: model.hasNodes, isValid: model.isValid)
    }
    private var canInsert: Bool { availability == .ready }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Diagramas").font(.headline)
                    Spacer()
                    // Recomeçar sem tirar nó a nó; "Desfazer" do editor traz o rascunho de volta.
                    Button("Novo Diagrama", systemImage: "plus") { model.startOver() }
                        .controlSize(.small)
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
                if let reason = insertError ?? availability.message {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("diagram-editor-insert-reason")
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, ScrollDissolve.restingTopInset + 4)
            .padding(.bottom, ScrollDissolve.restingBottomInset)
        }
        // Regras de vidro da barra lateral: o texto se dissolve sob o seletor e o rodapé, como no painel Desenhar.
        .dissolvesUnderFixedBars()
    }

    /// Só dá para arrastar o que daria para inserir: esmaecer sem tirar o arrasto deixava soltar um diagrama vazio no mural.
    @ViewBuilder
    private var dragSource: some View {
        let label = Label("Arrastar para o mural", systemImage: "hand.draw")
            .padding(8).background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 8))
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
        insertError = nil
        guard let session, let anchor = session.visibleBoardAnchor else {
            return fail(String(localized: "Não há área visível do mural para inserir o diagrama.", comment: "Erro ao inserir um diagrama"))
        }
        let diagram = model.finalDiagram
        let size = diagram.extent
        let position = BoardPoint(x: anchor.x - size.width / 2, y: anchor.y - size.height / 2)
        if !session.addDiagram(diagram, at: position) {
            fail(String(localized: "O mural não aceitou o diagrama; ele não foi inserido.", comment: "Erro ao inserir um diagrama"))
        }
    }

    private func fail(_ message: String) {
        insertError = message
        AccessibilityNotification.Announcement(message).post()
    }
}
