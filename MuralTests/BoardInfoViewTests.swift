import MuralKit
import Testing

@testable import Mural

/// Os textos puros do popover de informações do mural.
@Suite("Informações do mural: textos")
@MainActor
struct BoardInfoViewTests {
    private func cloud(_ database: BoardCloudInfo.Database, owner: String? = nil) -> BoardCloudInfo {
        BoardCloudInfo(
            database: database, zoneName: "zona", zoneOwnerName: "dono", ownerDisplayName: owner,
            permission: database == .private ? .owner : .readWrite)
    }

    @Test("Onde o mural está: neste Mac, iCloud privado, compartilhado por você ou por outra pessoa")
    func locationText() {
        #expect(BoardInfoView.location(of: nil, syncRole: nil) == "Neste Mac")
        // Sincronização desligada: mesmo com `cloud` no manifesto, o mural vale como local.
        #expect(BoardInfoView.location(of: cloud(.private), syncRole: nil) == "Neste Mac")
        #expect(BoardInfoView.location(of: cloud(.private), syncRole: .private) == "iCloud (privado)")
        #expect(BoardInfoView.location(of: cloud(.private), syncRole: .private, hasParticipants: true) == "Compartilhado por você")
        #expect(BoardInfoView.location(of: cloud(.shared, owner: "Ana"), syncRole: .shared) == "Compartilhado por Ana")
        #expect(BoardInfoView.location(of: cloud(.shared), syncRole: .shared) == "Compartilhado por outra pessoa")
    }

    @Test("A linha de totais fala de itens, pastas e textos livres")
    func itemsLineText() {
        #expect(BoardInfoView.itemsLine(items: 0, folders: 0) == "0 itens")
        #expect(BoardInfoView.itemsLine(items: 1, folders: 0) == "1 item")
        #expect(BoardInfoView.itemsLine(items: 7, folders: 2) == "7 itens em 2 pastas")
        #expect(BoardInfoView.itemsLine(items: 3, folders: 1) == "3 itens em 1 pasta")
        #expect(BoardInfoView.itemsLine(items: 0, folders: 0, freeTexts: 3) == "3 textos livres")
        #expect(BoardInfoView.itemsLine(items: 0, folders: 0, freeTexts: 1) == "1 texto livre")
        #expect(BoardInfoView.itemsLine(items: 2, folders: 0, freeTexts: 1) == "2 itens e 1 texto livre")
    }

    @Test("O tamanho em disco diz Indisponível quando a pasta não pôde ser lida")
    func diskSizeText() {
        #expect(BoardInfoView.DiskSize.calculating.text == "Calculando…")
        #expect(BoardInfoView.DiskSize.unavailable.text == "Indisponível")
    }
}
