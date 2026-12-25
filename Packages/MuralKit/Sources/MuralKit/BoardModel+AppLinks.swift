import Foundation

@MainActor
extension BoardModel {
    /// Cria um cartão de app para cada link e grava uma vez ao final, se criou algo.
    ///
    /// Repetidos (mesma `AppLinkSnapshot.dedupeKey`) dentro do lote ou já presentes na mesma pasta (ou soltos no mural, com
    /// `parentID == nil`) não viram cartão de novo. O título do cartão é o nome do item.
    /// - Returns: os ids dos cartões criados, na ordem do lote.
    @discardableResult
    public func importAppLinks(_ drafts: [AppLinkDraft], into parentID: UUID? = nil, at anchor: BoardPoint? = nil) -> [UUID] {
        guard !isReadOnly else { return refuseEdit([]) }
        // Pasta que sumiu: os cartões vão soltos para o mural (regra de `insertBatch`), então a conferência de repetidos olha o mural.
        let parentID = parentID.flatMap { item(id: $0)?.kind == .folder ? $0 : nil }
        var seen = Set(board.items.filter { $0.parentID == parentID }.compactMap { $0.appLink?.dedupeKey })
        let now = Date.now
        var pending: [BoardItem] = []
        for draft in drafts {
            let snapshot = draft.snapshot
            guard seen.insert(snapshot.dedupeKey).inserted else { continue }
            let trimmedCaption = draft.caption?.trimmingCharacters(in: .whitespacesAndNewlines)
            pending.append(
                BoardItem(
                    kind: .appLink, title: snapshot.displayName, createdAt: now.addingTimeInterval(Double(pending.count) * 0.001),
                    parentID: parentID, caption: trimmedCaption?.isEmpty == false ? trimmedCaption : nil, appLink: snapshot,
                    titleSetByUser: draft.titleSetByUser))
        }
        let created = insertBatch(pending, anchor: anchor)
        if !created.isEmpty { persist() }
        return created.map(\.id)
    }

    /// Guarda o lugar resolvido de um cartão de app (ex.: Tempo). Recusa cartões do Mapas (`app == .maps`) para não persistir
    /// coordenadas ou endereços retornados pelo MapKit em disco (Anexo 6 §2.5).
    /// - Returns: `false`, sem gravar, se o cartão não é de app, é `.maps` ou nada mudou.
    @discardableResult
    public func updateAppLinkPlace(itemID: UUID, place: PlaceInfo?, subtitle: String?) -> Bool {
        guard !isReadOnly else { return false }
        guard var item = item(id: itemID), item.kind == .appLink, var snapshot = item.appLink,
            snapshot.app != .maps,
            snapshot.place != place || snapshot.subtitle != subtitle
        else { return false }
        snapshot.place = place
        snapshot.subtitle = subtitle
        item.appLink = snapshot
        board.update(item)
        persist()
        return true
    }

    /// Troca o estado guardado do evento do Calendário e, quando vem o `title` atual dele, o título guardado no cartão.
    ///
    /// O título é aparado e cortado como na leitura (`AppLinkSnapshot`); vazio é ignorado, para o Calendário nunca apagar o nome do
    /// cartão. O nome que o cartão mostra (`BoardItem.title`) só acompanha se a pessoa não o trocou no Mural, isto é, se ele ainda era
    /// o título guardado (`displayName`); num cartão renomeado, o título novo vai só para o registro do evento e o nome fica.
    /// Num mural só para ver (`isReadOnly`) fica como está: quem mantém o cartão é o Mac de quem o criou.
    /// O `identifier` (deste Mac) guardado é mantido quando o evento é o mesmo (`externalIdentifier` igual): senão dois Macs com
    /// ids locais diferentes trocariam o valor a cada conferência, em ida e volta pelo iCloud.
    /// - Returns: `false`, sem gravar, se o cartão não é de app ou nada mudou.
    @discardableResult
    public func updateCalendarEvent(itemID: UUID, event: EventInfo, title: String? = nil) -> Bool {
        guard !isReadOnly else { return false }
        guard var item = item(id: itemID), item.kind == .appLink, var snapshot = item.appLink else { return false }
        var event = event
        if let old = snapshot.event, !old.identifier.isEmpty, let external = old.externalIdentifier,
            external == event.externalIdentifier
        {
            event.identifier = old.identifier
        }
        var changed = snapshot.event != event
        snapshot.event = event
        // Aparar DEPOIS do corte: o resultado é o próprio título que fica guardado, então a conferência seguinte o acha igual.
        let storedTitle = snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let calendarTitle = title.map { String($0.prefix(AppLinkSnapshot.maxTitleLength)).trimmingCharacters(in: .whitespacesAndNewlines) }
        if let calendarTitle, !calendarTitle.isEmpty, calendarTitle != storedTitle {
            let matchesUnrenamedCard =
                if item.titleSetByUser {
                    false
                } else if storedTitle.isEmpty {
                    item.title == snapshot.app.displayName || Self.defaultCalendarTitles.contains(item.title)
                } else {
                    item.title == storedTitle
                }
            if matchesUnrenamedCard { item.title = calendarTitle }
            snapshot.title = calendarTitle
            changed = true
        }
        guard changed else { return false }
        item.appLink = snapshot
        board.update(item)
        persist()
        return true
    }

    /// Nomes padrão do app Calendário nos idiomas do Buvard: um evento criado sem título em um idioma e aberto em outro continua
    /// acompanhando o título do Calendário sem sobrescrever cartões renomeados pela pessoa.
    private static let defaultCalendarTitles: Set<String> = [
        "Calendário", "Calendar", "Calendario", "Kalender", "Calendrier",
    ]

    /// Marca o evento como não encontrado no Calendário deste Mac, mantendo o último estado conhecido.
    ///
    /// Vale mesmo num mural só para ver: o estado é deste Mac (`SharedFieldPolicy`) e não muda o que as outras pessoas veem.
    /// - Returns: `false`, sem gravar, se o cartão não tem evento ou já estava marcado.
    @discardableResult
    public func markCalendarEventMissing(_ itemID: UUID) -> Bool {
        guard var item = item(id: itemID), item.kind == .appLink, var snapshot = item.appLink, var event = snapshot.event,
            !event.isMissing
        else { return false }
        event.isMissing = true
        snapshot.event = event
        item.appLink = snapshot
        board.update(item)
        persist()
        return true
    }
}
