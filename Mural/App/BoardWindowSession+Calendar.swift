import Foundation
import MuralKit

extension BoardWindowSession {
    /// Cria um cartão de evento para cada escolhido, na pasta pedida, com uma entrada de desfazer só.
    @discardableResult
    func addCalendarEvents(_ events: [CalendarEvent], into folderID: UUID?, at anchor: BoardPoint? = nil) -> [UUID] {
        let drafts = events.compactMap { event -> AppLinkDraft? in
            guard let url = event.info.calendarURL else { return nil }
            return AppLinkDraft(app: .calendar, url: url, title: event.title.isEmpty ? nil : event.title, event: event.info)
        }
        return importAppLinks(drafts, into: folderID, at: anchor, undoName: "Adicionar Eventos")
    }

    /// Os cartões de evento ligados ao Calendário deste Mac (evento importado de pacote não tem identificador).
    var hasCalendarEventCards: Bool {
        model?.board.items.contains { $0.appLink?.event.map { !$0.identifier.isEmpty } ?? false } ?? false
    }

    /// O Calendário avisou alguma mudança depois da última conferência.
    var hasUncheckedCalendarChanges: Bool { checkedCalendarChanges != calendar.changeCount }

    /// Volta ao app ou ao mural (troca de aba): relê SEMPRE, porque o aviso do EventKit (`changeCount`) pode se perder (mural em
    /// aba de fundo, janela fechada). A consulta é síncrona na linha principal, uma por cartão de evento.
    func refreshCalendarEventsOnReturn() async { await refreshCalendarEvents() }

    /// Confere cada cartão de evento com o Calendário e atualiza o que mudou ou sumiu.
    func refreshCalendarEvents() async {
        guard let model, !isClosed else { return }
        checkedCalendarChanges = calendar.changeCount
        let epoch = presentationEpoch
        var results: [(UUID, EventLookup)] = []
        for item in model.board.items {
            guard let event = item.appLink?.event, !event.identifier.isEmpty else { continue }
            results.append((item.id, calendar.lookup(event)))
        }
        guard !isClosed, presentationEpoch == epoch else { return }
        var changed = false
        for (id, lookup) in results {
            switch lookup {
            case .found(let info, let title):
                if model.updateCalendarEvent(itemID: id, event: info, title: title) { changed = true }
            case .missing:
                if model.markCalendarEventMissing(id) { changed = true }
            case .unavailable:
                break
            }
        }
        if changed { captureBoardIfNeeded() }
    }
}
