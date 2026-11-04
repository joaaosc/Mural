import Foundation
import MuralKit
import Testing

@testable import Mural

/// O valor falado de cada tipo de cartão e o da linha da barra lateral.
@Suite("Valor de acessibilidade")
@MainActor
struct CardAccessibilityValueTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Cartão de texto sem legenda nem cor não tem valor")
    func plainNoteIsEmpty() {
        #expect(CardAccessibilityValue.text(for: BoardItem(kind: .text, title: "Nota")) == "")
    }

    @Test("Cartão de texto só com cor mantém \"Cor: …\" exato")
    func colorOnly() {
        let item = BoardItem(kind: .text, title: "Nota", colorTag: .green)
        #expect(CardAccessibilityValue.text(for: item) == "Cor: Verde")
    }

    @Test("Etiquetas com nome entram no fim do valor falado")
    func namedTagsAreSpoken() {
        var item = BoardItem(kind: .text, title: "Nota", colorTag: .green)
        item.tags = ["a", "b"]
        #expect(CardAccessibilityValue.text(for: item) == "Cor: Verde, Etiquetas: a, b")
    }

    @Test("Vídeo diz o tipo e, com a prévia aberta, o estado dela")
    func videoSaysKindAndPreview() {
        let item = BoardItem(kind: .video, title: "Clipe", caption: "Festa", colorTag: .green)
        #expect(CardAccessibilityValue.text(for: BoardItem(kind: .video, title: "Clipe")) == "Vídeo")
        #expect(CardAccessibilityValue.text(for: item) == "Festa, Vídeo, Cor: Verde")
        #expect(CardAccessibilityValue.text(for: item, videoPreview: .loading) == "Festa, Vídeo, prévia carregando, Cor: Verde")
        #expect(CardAccessibilityValue.text(for: BoardItem(kind: .video, title: "Clipe"), videoPreview: .ready) == "Vídeo, prévia pronta")
    }

    @Test("Cartão que não é vídeo nunca menciona prévia")
    func nonVideoIgnoresPreview() {
        #expect(CardAccessibilityValue.text(for: BoardItem(kind: .image, title: "Foto"), videoPreview: .ready) == "")
    }

    @Test("Pasta diz a contagem no singular e no plural, antes da cor")
    func folderCount() {
        let folder = BoardItem(kind: .folder, title: "Casa", colorTag: .red)
        #expect(CardAccessibilityValue.text(for: folder, childCount: 1) == "1 item, Cor: Vermelho")
        #expect(CardAccessibilityValue.text(for: folder, childCount: 0) == "0 itens, Cor: Vermelho")
        #expect(CardAccessibilityValue.text(for: folder, childCount: 3).hasPrefix("3 itens"))
    }

    @Test("Lembrete pendente diz o prazo e, passado o dia, o atraso")
    func reminderDue() {
        let late = ReminderSnapshot(identifier: "a", title: "Pagar", dueDate: now.addingTimeInterval(-3 * 86_400))
        let soon = ReminderSnapshot(identifier: "b", title: "Pagar", dueDate: now.addingTimeInterval(3 * 86_400))
        let lateText = CardAccessibilityValue.text(
            for: BoardItem(kind: .reminder, title: "Pagar", reminder: late), now: now, calendar: calendar)
        let soonText = CardAccessibilityValue.text(
            for: BoardItem(kind: .reminder, title: "Pagar", reminder: soon), now: now, calendar: calendar)
        #expect(lateText.hasPrefix("Atrasado, prazo: "))
        #expect(soonText.hasPrefix("Prazo: "))
    }

    @Test("Lembrete sem data não tem valor")
    func reminderWithoutDate() {
        let reminder = ReminderSnapshot(identifier: "a", title: "Ligar")
        #expect(CardAccessibilityValue.text(for: BoardItem(kind: .reminder, title: "Ligar", reminder: reminder)) == "")
    }

    @Test("Música diz o tipo e o artista; sem artista, só o tipo")
    func music() {
        let withArtist = MusicSnapshot(kind: .song, title: "Faixa", subtitle: "Artista")
        let without = MusicSnapshot(kind: .song, title: "Faixa")
        #expect(
            CardAccessibilityValue.text(for: BoardItem(kind: .music, title: "Faixa", music: withArtist))
                == "\(withArtist.kind.displayName), Artista")
        #expect(
            CardAccessibilityValue.text(for: BoardItem(kind: .music, title: "Faixa", music: without))
                == without.kind.displayName)
    }

    @Test("Linha da barra lateral diz onde o mural está")
    func sidebarValue() {
        let date = Date(timeIntervalSince1970: 0)
        let plain = SidebarMuralRow.spokenValue(updatedAt: date, role: nil)
        #expect(SidebarMuralRow.spokenValue(updatedAt: date, role: .shared) == plain + ", Compartilhado")
        #expect(SidebarMuralRow.spokenValue(updatedAt: date, role: .private) == plain + ", No iCloud")
    }
}
