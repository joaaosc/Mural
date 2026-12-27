import Foundation
import MuralKit
import MuralSearch
import Testing

@testable import Mural

/// O valor falado de cada tipo de cartão e o da linha da barra lateral.
@Suite("Valor de acessibilidade")
@MainActor
struct CardAccessibilityValueTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Sem acesso ao app, o valor do lembrete e do evento ligado diz isso; importado não")
    func accessNoticeIsSpoken() {
        let reminder = BoardItem(kind: .reminder, title: "Ligar", reminder: ReminderSnapshot(identifier: "a", title: "Ligar"))
        #expect(CardAccessibilityValue.text(for: reminder, accessNotice: "Sem acesso ao Lembretes") == "sem acesso ao Lembretes")
        let detached = BoardItem(kind: .reminder, title: "Ligar", reminder: ReminderSnapshot(identifier: "", title: "Ligar"))
        #expect(CardAccessibilityValue.text(for: detached, accessNotice: "Sem acesso ao Lembretes") == "importado")
        func event(_ id: String) -> BoardItem {
            let info = EventInfo(identifier: id, start: now, end: now.addingTimeInterval(3_600))
            let snapshot = AppLinkSnapshot(app: .calendar, url: URL(string: "ical://")!, title: "Reunião", event: info)
            return BoardItem(kind: .appLink, title: "Reunião", appLink: snapshot)
        }
        let spoken = CardAccessibilityValue.text(for: event("x"), accessNotice: "Sem acesso ao Calendário")
        #expect(spoken.hasSuffix("sem acesso ao Calendário"))
        let imported = CardAccessibilityValue.text(for: event(""), accessNotice: "Sem acesso ao Calendário")
        #expect(!imported.contains("sem acesso"))
        #expect(imported.hasSuffix("importado"))
    }

    @Test("Lembrete e evento apagados no app de origem dizem isso")
    func missingTargetIsSpoken() {
        let reminder = ReminderSnapshot(identifier: "a", title: "Ligar", isMissing: true)
        #expect(CardAccessibilityValue.text(for: BoardItem(kind: .reminder, title: "Ligar", reminder: reminder)) == "apagado no Lembretes")
        var info = EventInfo(identifier: "x", start: now, end: now.addingTimeInterval(3_600))
        info.isMissing = true
        let snapshot = AppLinkSnapshot(app: .calendar, url: URL(string: "ical://")!, title: "Reunião", event: info)
        let item = BoardItem(kind: .appLink, title: "Reunião", appLink: snapshot)
        #expect(CardAccessibilityValue.text(for: item).hasSuffix("apagado no Calendário"))
    }

    @Test("A tabela diz o tipo e o tamanho; sem título, o rótulo já é o tipo")
    func tableSizeIsSpoken() {
        var item = BoardItem(kind: .table, title: "Vendas", table: .preview)
        #expect(CardAccessibilityValue.label(for: item) == "Vendas")
        #expect(CardAccessibilityValue.text(for: item) == "Tabela, 6 linhas, 3 colunas")
        item.title = ""
        #expect(CardAccessibilityValue.label(for: item) == "Tabela")
        #expect(CardAccessibilityValue.text(for: item) == "6 linhas, 3 colunas")
    }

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

    @Test("Foto ou vídeo sem título se chamam pelo tipo; com título, pelo título")
    func untitledMediaIsNamedByKind() {
        #expect(CardAccessibilityValue.label(for: BoardItem(kind: .image, title: "")) == "Foto")
        #expect(CardAccessibilityValue.label(for: BoardItem(kind: .video, title: "")) == "Vídeo")
        #expect(CardAccessibilityValue.label(for: BoardItem(kind: .image, title: "Praia")) == "Praia")
    }

    @Test("O nome visível de um cartão: título; foto e vídeo sem título, o tipo; o resto fica vazio")
    func visibleNameFallsBackToKindForMedia() {
        #expect(CardAccessibilityValue.name(for: BoardItem(kind: .image, title: "")) == "Foto")
        #expect(CardAccessibilityValue.name(for: BoardItem(kind: .video, title: "")) == "Vídeo")
        #expect(CardAccessibilityValue.name(for: BoardItem(kind: .video, title: "Clipe")) == "Clipe")
        #expect(CardAccessibilityValue.name(for: BoardItem(kind: .text, title: "")) == "")
    }

    @Test("A linha de busca de foto sem título diz Foto; os outros sem título seguem Sem título")
    func searchRowNamesUntitledMedia() {
        func shown(_ kind: ItemKind, _ title: String) -> String {
            SearchHitRow.shownTitle(
                of: SearchDocument(locating: UUID(), kind: kind, title: title, in: BoardID(), boardName: "Mural"))
        }
        #expect(shown(.image, "") == "Foto")
        #expect(shown(.video, "") == "Vídeo")
        #expect(shown(.text, "") == "Sem título")
        #expect(shown(.image, "Praia") == "Praia")
    }

    @Test("Vídeo sem título é falado uma vez só: o rótulo já diz o tipo")
    func untitledVideoIsSpokenOnce() {
        let item = BoardItem(kind: .video, title: "")
        #expect(CardAccessibilityValue.label(for: item) == "Vídeo")
        #expect(CardAccessibilityValue.text(for: item) == "")
        #expect(CardAccessibilityValue.text(for: item, videoPreview: .ready) == "prévia pronta")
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

    @Test("Música diz só o tipo, também quando um mural antigo ainda guarda o artista", arguments: ["Artista", nil])
    func music(artist: String?) {
        let music = MusicSnapshot(kind: .song, title: "Faixa", subtitle: artist)
        #expect(CardAccessibilityValue.text(for: BoardItem(kind: .music, title: "Faixa", music: music)) == music.kind.displayName)
    }

    @Test("Linha da barra lateral diz onde o mural está")
    func sidebarValue() {
        let date = Date(timeIntervalSince1970: 0)
        let plain = SidebarMuralRow.spokenValue(updatedAt: date, role: nil)
        #expect(SidebarMuralRow.spokenValue(updatedAt: date, role: .shared) == plain + ", Compartilhado")
        #expect(SidebarMuralRow.spokenValue(updatedAt: date, role: .private) == plain + ", No iCloud")
    }
}
