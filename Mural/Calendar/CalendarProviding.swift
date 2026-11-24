import Foundation
import MuralKit

/// Um evento do Calendário como a folha de escolha o mostra: o título (que vira o nome do cartão) e o estado guardado no cartão.
struct CalendarEvent: Identifiable, Hashable, Sendable {
    var title: String
    var info: EventInfo
    /// `calendarIdentifier` do calendário do evento, para a coluna de filtro da folha. Só do app: não vai para o formato.
    var calendarID: String?

    /// Uma ocorrência de evento repetido tem o mesmo identificador das outras: o início a distingue na lista.
    var id: String { "\(info.identifier)|\(info.start.timeIntervalSinceReferenceDate)" }
}

/// Um calendário da coluna de filtro da folha. O `id` é o `calendarIdentifier` (o título repete entre contas).
struct CalendarSummary: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var colorHex: String?
    /// Nome da conta, para desempatar títulos iguais.
    var sourceTitle: String?
}

/// Resultado de procurar de novo um evento já guardado num cartão.
enum EventLookup: Equatable {
    /// O evento como está agora no Calendário. O título vai fora do `EventInfo`: o cartão tem o seu e o evento guardado não o
    /// duplica no arquivo nem no iCloud; ele só serve para o cartão acompanhar o Calendário (`BoardModel.updateCalendarEvent`).
    case found(EventInfo, title: String)
    /// O evento não existe mais neste Mac.
    case missing
    /// Sem acesso ao Calendário (ou evento sem ligação): não dá para saber.
    case unavailable
}

/// Ponte com o app Calendário. Há uma versão real (EventKit) e uma falsa para testes. A permissão usa os mesmos estados do Lembretes.
@MainActor
protocol CalendarProviding: AnyObject {
    var access: RemindersAccess { get }
    /// Sobe sempre que o app Calendário muda.
    var changeCount: Int { get }
    func requestAccess() async -> RemindersAccess
    /// Eventos dos próximos `days` dias, em ordem de início, do calendário `calendarID` (`nil` = todos). O corte de
    /// `CalendarEventLimits.maximum` vem DEPOIS do filtro.
    func upcomingEvents(days: Int, calendarID: String?) -> [CalendarEvent]
    /// Calendários de eventos (só com acesso total).
    func calendars() -> [CalendarSummary]
    func lookup(_ info: EventInfo) -> EventLookup
    /// Abre o app Calendário, para a pessoa criar o evento lá (não há API pública que abra "novo evento").
    func openNativeApp()
}

extension CalendarProviding {
    func upcomingEvents(days: Int) -> [CalendarEvent] { upcomingEvents(days: days, calendarID: nil) }
}

enum CalendarEventLimits {
    static let maximum = 500
}

/// Escolhe, entre as ocorrências de um evento repetido (mesmo identificador), a que o cartão guardou: a de início mais perto do
/// guardado, a menos de um dia. Compartilhada pela ponte real e pela falsa, para os testes cobrirem a regra. Devolve a ocorrência
/// inteira, com o título dela: uma ocorrência editada à parte pode ter título diferente das outras.
enum CalendarEventMatching {
    static func closest(to info: EventInfo, in candidates: [CalendarEvent]) -> CalendarEvent? {
        let day: TimeInterval = 86_400
        func distance(_ other: CalendarEvent) -> TimeInterval { abs(other.info.start.timeIntervalSince(info.start)) }
        return candidates.filter { distance($0) < day }.min { distance($0) < distance($1) }
    }
}

extension EventInfo {
    /// O endereço do evento no Calendário (`ical://ekevent/<dia>/<id>`), usado como link do cartão. Formato observado em fontes
    /// não oficiais (não documentado pela Apple): se o app não o entender, `AppLinkOpener` abre só o Calendário. O dia segue o
    /// fuso do evento no dia inteiro e o do Mac nos demais; a barra do identificador é escapada.
    var calendarURL: URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = CalendarEventFormat.zone(for: self, default: .current)
        formatter.dateFormat = "yyyyMMdd"
        let day = formatter.string(from: start)
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("/")
        guard let id = identifier.addingPercentEncoding(withAllowedCharacters: allowed), !id.isEmpty else { return nil }
        return URL(string: "ical://ekevent/\(day)/\(id)?method=show&options=more")
    }
}
