import AppKit
import Foundation
import MuralKit

/// O que as ligações do mural fazem na janela: marcar, ligar, apagar, inverter e mudar a ponta ou a cor, sempre pela sessão (com
/// desfazer). `nil` no lugar dele deixa as ligações só desenhadas, sem clique nem menu (prévias, nível coberto).
struct ConnectorActions {
    /// A ligação marcada agora (`BoardWindowSession.selectedConnectorID`).
    var selectedID: UUID?
    /// Sem permissão de edição, o menu da ligação aparece com as ações desligadas e a leitura de tela não as oferece.
    var canEdit: Bool
    /// Marca a ligação; `nil` tira a marcação.
    var select: @MainActor (UUID?) -> Void
    var delete: @MainActor (UUID) -> Void
    var reverse: @MainActor (UUID) -> Void
    /// Se inverter a ligação é possível: não, quando o sentido contrário entre os mesmos cartões já tem a sua ligação.
    var canReverse: @MainActor (UUID) -> Bool
    var setHead: @MainActor (BoardConnector.Head, UUID) -> Void
    var setColor: @MainActor (InkColor?, UUID) -> Void
    /// Liga o primeiro cartão ao segundo (a ferramenta Ligar Cartões).
    var connect: @MainActor (UUID, UUID) -> Void
}

extension ConnectorActions {
    /// As ações sobre as ligações do mural aberto na janela.
    @MainActor
    init(session: BoardWindowSession) {
        self.init(
            selectedID: session.selectedConnectorID, canEdit: session.canEdit, select: session.selectConnector,
            delete: { session.deleteConnector(id: $0) }, reverse: { session.reverseConnector(id: $0) },
            canReverse: { session.canReverseConnector(id: $0) },
            setHead: { session.setConnectorHead($0, id: $1) }, setColor: { session.setConnectorColor($0, id: $1) },
            connect: {
                // Ligação criada é um gesto com efeito: a ferramenta volta ao ponteiro, a não ser que o Shift esteja apertado.
                guard session.connect(from: $0, to: $1) != nil else { return }
                session.ink.finishGesture(keepingTool: NSEvent.modifierFlags.contains(.shift))
            })
    }
}
