import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Botão Compartilhar da barra")
@MainActor
struct ShareButtonLabelTests {
    private func size(_ symbolName: String, hasWarning: Bool = false) -> CGSize {
        NSHostingView(rootView: ShareButtonLabel(symbolName: symbolName, hasWarning: hasWarning)).fittingSize
    }

    @Test("O rótulo mede o mesmo, e mais que zero, com os dois símbolos de estado e com o selo de aviso")
    func constantSize() {
        let invite = size("person.crop.circle.badge.plus")
        #expect(invite.width > 0 && invite.height > 0)
        #expect(size("person.2.fill") == invite, "trocar de estado não pode mexer na largura que a barra reservou")
        #expect(size("person.2.fill", hasWarning: true) == invite, "o selo é sobreposto e não ocupa lugar")
    }

    @Test("Os símbolos que o estado do mural escolhe são exatamente os que o rótulo reserva")
    func reservedSymbolsMatchDisplay() {
        func display(_ cloud: BoardCloudInfo?) -> ShareDisplay {
            ShareDisplay(boardName: "Casa", cloud: cloud, share: nil, issue: nil, isSending: false, accountAvailable: true)
        }
        let guest = BoardCloudInfo(database: .shared, zoneName: "mural", zoneOwnerName: "dono", permission: .readOnly)
        #expect(Set([display(nil), display(guest)].map(\.buttonSymbolName)) == Set(ShareButtonLabel.symbolNames))
    }
}
