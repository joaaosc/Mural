import Foundation
import MuralKit

/// Um evento do Calendário como a folha de escolha o mostra: o título (que vira o nome do cartão) e o estado guardado no cartão.
struct CalendarEvent: Identifiable, Hashable, Sendable {
    var title: String
    var info: EventInfo

    /// Uma ocorrência de evento repetido tem o mesmo identificador das outras: o início a distingue na lista.
    var id: String { "\(info.identifier)|\(info.start.timeIntervalSinceReferenceDate)" }
}

/// Resultado de procurar de novo um evento já guardado num cartão.
enum EventLookup: Equatable {
    case found(EventInfo)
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
    /// Eventos de todos os calendários nos próximos `days` dias, em ordem de início (no máximo `CalendarEventLimits.maximum`).
    func upcomingEvents(days: Int) -> [CalendarEvent]
    func lookup(_ info: EventInfo) -> EventLookup
    func open(_ info: EventInfo)
}

enum CalendarEventLimits {
    static let maximum = 500
}

extension EventInfo {
    /// O endereço do evento no Calendário. Formato observado em fontes não oficiais (não documentado pela Apple): se o app não
    /// o entender, `CalendarEventOpener` abre só o Calendário.
    var calendarURL: URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let day = formatter.string(from: start)
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("/")
        guard let id = identifier.addingPercentEncoding(withAllowedCharacters: allowed), !id.isEmpty else { return nil }
        return URL(string: "ical://ekevent/\(day)/\(id)?method=show&options=more")
    }
}
