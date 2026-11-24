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

    /// Confere cada cartão de evento com o Calendário e atualiza o que mudou ou sumiu. Uma passagem por vez (`SystemSyncGate`).
    func refreshCalendarEvents() async {
        await calendarGate.run { await performCalendarRefresh() }
    }

    private func performCalendarRefresh() async {
        guard let model, !isClosed else { return }
        checkedCalendarChanges = calendar.changeCount
        let epoch = presentationEpoch
        let items = model.board.items.compactMap { item in
            item.appLink?.event.flatMap { $0.identifier.isEmpty ? nil : (item.id, $0) }
        }
        var changed = false
        for (index, (id, read)) in items.enumerated() {
            let lookup = calendar.lookup(read)
            guard !isClosed, presentationEpoch == epoch else { return }
            // Só vale se o cartão ainda é o que foi consultado (a passagem cede a linha principal entre lotes).
            if model.item(id: id)?.appLink?.event == read {
                switch lookup {
                case .found(let info, let title):
                    if model.updateCalendarEvent(itemID: id, event: info, title: title) { changed = true }
                case .missing:
                    if model.markCalendarEventMissing(id) { changed = true }
                case .unavailable:
                    break
                }
            }
            if items.count > SystemSyncGate.yieldsAbove, index % SystemSyncGate.batchSize == SystemSyncGate.batchSize - 1 {
                await Task.yield()
            }
        }
        if changed { captureBoardIfNeeded() }
    }
}
