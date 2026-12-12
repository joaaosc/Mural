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

    /// Volta ao app (`didBecomeActive`): relê SEMPRE, porque o aviso do Calendário pode ter se perdido com o app no fundo.
    func refreshCalendarEventsOnAppActivation() async { await refreshCalendarEvents() }

    /// Troca de aba: relê só se o app avisou mudança desde a última conferência; o contador é do provedor compartilhado e não se
    /// perde com a aba no fundo. Voltar ao app usa `refreshCalendarEventsOnAppActivation`, que relê sempre.

    func refreshCalendarEventsOnReturn() async {
        guard hasUncheckedCalendarChanges else { return }
        await refreshCalendarEvents()
    }

    /// Confere cada cartão de evento com o Calendário e atualiza o que mudou ou sumiu. Uma passagem por vez (`SystemSyncGate`).
    func refreshCalendarEvents() async {
        await calendarGate.run { await performCalendarRefresh() }
    }

    private func performCalendarRefresh() async {
        guard let model, !isClosed else { return }
        let seenChanges = calendar.changeCount
        let epoch = presentationEpoch
        let items = model.board.items.compactMap { item in
            item.appLink?.event.flatMap { $0.identifier.isEmpty ? nil : (item.id, $0) }
        }
        var changed = false
        for (index, (id, read)) in items.enumerated() {
            let lookup = await calendar.lookup(read)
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
        // Só ao terminar: uma passagem interrompida pela troca de aba deixa o aviso por conferir, e a volta à aba relê.
        checkedCalendarChanges = seenChanges
        if changed { captureBoardIfNeeded() }
    }
}
