#if DEBUG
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
        #expect(invite == CGSize(width: WindowToolbar.shareLabelSide, height: WindowToolbar.shareLabelSide))
        #expect(size("person.2.fill") == invite, "trocar de estado não pode mexer na largura que a barra reservou")
        #expect(size("person.2.fill", hasWarning: true) == invite, "o selo é sobreposto e não ocupa lugar")
    }

    @Test("O menu de exportação ocupa o mesmo quadrado que os controles nativos da barra")
    func exportMenuSize() throws {
        let env = try SyncEnvironment()
        defer { env.removeFiles() }
        let bar = WindowToolbar(tabs: env.tabs, undoState: UndoState())
        let item = try #require(bar.toolbar(bar.toolbar, itemForItemIdentifier: .export, willBeInsertedIntoToolbar: false))
        let view = try #require(item.view)
        #expect(view.fittingSize == CGSize(width: 36, height: 36))
    }

    @Test("O conteúdo hospedado na barra mede o mesmo sem mural salvo (item escondido) e com um mural salvo na aba")
    func hostedContentSizeIsTheSameInBothStates() async throws {
        let env = try SyncEnvironment()
        defer { env.removeFiles() }
        let bar = WindowToolbar(tabs: env.tabs, undoState: UndoState())
        // O que a barra mede é a view hospedada do item, não só o rótulo: o botão em volta também conta.
        func hostedSize() throws -> CGSize {
            let item = try #require(bar.toolbar(bar.toolbar, itemForItemIdentifier: .iCloudShare, willBeInsertedIntoToolbar: false))
            return try #require(item.view).fittingSize
        }
        #expect(env.tabs.shareTarget == nil)
        let hidden = try hostedSize()
        #expect(hidden.width > 0 && hidden.height > 0, "a hospedagem nunca começa com tamanho zero")

        let id = try await env.seed(items: [])
        let tab = try #require(env.tabs.open(.saved(id), title: "Aberto"))
        await waitUntil("a aba carregar") { tab.session.model != nil }
        #expect(env.tabs.shareTarget != nil)
        #expect(try hostedSize() == hidden, "trocar de estado não pode mexer na largura que a barra reservou")
        await env.finish()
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
#endif
