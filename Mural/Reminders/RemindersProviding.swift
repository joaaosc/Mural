import Foundation
import MuralKit

/// Situação da permissão de acesso ao app Lembretes.
enum RemindersAccess: Equatable, Sendable {
    case notDetermined
    case denied
    /// Bloqueado por Tempo de Uso ou perfil de gerenciamento: a pessoa não controla.
    case restricted
    case granted
}

/// Uma lista do app Lembretes.
struct ReminderList: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    /// Cor da lista, no formato `#RRGGBB`.
    var colorHex: String?
}

/// O aviso visível no cartão quando o Buvard não pode ler o app nativo: sem ele o cartão congelaria sem explicação.
enum SystemAccessNotice {
    static func text(app: String, access: RemindersAccess) -> String? {
        access == .granted ? nil : "Sem acesso ao \(app)"
    }

    /// Os dois avisos que as faces leem direto das pontes do app: o Observation as refaz quando a permissão muda.
    static func reminders() -> String? { text(app: "Lembretes", access: RemindersCenter.shared.access) }
    static func calendar() -> String? { text(app: "Calendário", access: CalendarCenter.shared.access) }
}

/// Resultado de procurar de novo um lembrete já guardado num cartão.
enum ReminderLookup: Equatable {
    case found(ReminderSnapshot)
    /// O lembrete não existe mais.
    case missing
    /// Sem acesso ao Lembretes: não dá para saber.
    case unavailable
}

/// Ponte com o app Lembretes. Há uma versão real (EventKit) e uma falsa para testes.
@MainActor
protocol RemindersProviding: AnyObject {
    var access: RemindersAccess { get }
    /// Sobe sempre que o app Lembretes muda.
    var changeCount: Int { get }
    func requestAccess() async -> RemindersAccess
    func lists() -> [ReminderList]
    /// Lança quando o app Lembretes não responde (lista que sumiu, leitura que falhou): lista vazia é só lista vazia.
    func reminders(inList listID: String, includingCompleted: Bool) async throws -> [ReminderSnapshot]
    func lookup(_ snapshot: ReminderSnapshot) async -> ReminderLookup
    func setCompleted(_ completed: Bool, for snapshot: ReminderSnapshot) async throws -> ReminderSnapshot
    func open(_ snapshot: ReminderSnapshot)
    /// Abre o app Lembretes, para a pessoa criar o lembrete lá (não há API pública que abra "novo lembrete").
    func openNativeApp()
}
