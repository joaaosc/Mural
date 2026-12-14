import Foundation
import MuralKit
import SwiftUI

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
/// Só `.denied` e `.restricted`: antes de a pessoa ser perguntada (`.notDetermined`) o cartão não acusa nada; a página dele oferece
/// "Permitir acesso".
enum SystemAccessNotice {
    static func text(app: String, access: RemindersAccess) -> String? {
        switch access {
        case .denied, .restricted:
            String(localized: "Sem acesso ao \(app)", comment: "Aviso num cartão; o valor é o nome do app do sistema")
        case .notDetermined, .granted: nil
        }
    }

    /// Os dois avisos, lidos do provedor DA SESSÃO (o que o teste injeta): o Observation refaz a face quando a permissão muda.
    static func reminders(_ provider: any RemindersProviding) -> String? {
        text(
            app: String(localized: "Lembretes", comment: "Nome do app Lembretes da Apple: use o nome oficial no seu idioma"),
            access: provider.access)
    }

    static func calendar(_ provider: any CalendarProviding) -> String? {
        text(
            app: String(localized: "Calendário", comment: "Nome do app Calendário da Apple: use o nome oficial no seu idioma"),
            access: provider.access)
    }
}

/// As pontes da sessão que as faces dos cartões leem. A raiz do mural põe as da sessão; fora dela (capas, prévias) valem as globais.
/// Igualdade por identidade: a raiz refeita por outro motivo cria outro valor com as mesmas pontes, e o ambiente não pode passar
/// a "mudado" para os cartões que o leem (todos, pelo aviso de acesso).
struct SystemProviders: Equatable {
    var reminders: any RemindersProviding
    var calendar: any CalendarProviding

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.reminders === rhs.reminders && lhs.calendar === rhs.calendar }
}

extension EnvironmentValues {
    @Entry var systemProviders = SystemProviders(reminders: RemindersCenter.shared, calendar: CalendarCenter.shared)
}

/// O que a página de um lembrete ou de um evento mostra quando não há acesso ao app: o caminho para religá-lo.
struct SystemAccessPrompt: View {
    static let remindersDeniedMessage = String(
        localized:
            "O acesso ao Lembretes está desligado. Ative o Buvard em Ajustes do Sistema › Privacidade e Segurança › Lembretes.",
        comment: "Orienta a reativar o acesso; use os nomes oficiais dos painéis do macOS no idioma da pessoa"
    )
    static let calendarsDeniedMessage = String(
        localized:
            "O acesso ao Calendário está desligado. Ative o Buvard em Ajustes do Sistema › Privacidade e Segurança › Calendários.",
        comment: "Orienta a reativar o acesso; use os nomes oficiais dos painéis do macOS no idioma da pessoa"
    )

    let app: String
    let access: RemindersAccess
    let pane: SystemSettingsPane
    let deniedMessage: String
    let request: () async -> Void

    var body: some View {
        switch access {
        case .granted:
            EmptyView()
        case .notDetermined:
            HStack {
                Label("Permita o acesso ao \(app) para o cartão acompanhar o app.", systemImage: "lock.fill").foregroundStyle(.secondary)
                Button("Permitir acesso") { Task { await request() } }
            }
        case .denied:
            VStack(alignment: .leading, spacing: 8) {
                Label(deniedMessage, systemImage: "lock.fill")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                Button("Abrir Ajustes do Sistema…") { pane.open() }
            }
        case .restricted:
            Label("Sem acesso ao \(app)", systemImage: "lock.fill").foregroundStyle(.secondary)
        }
    }
}

/// Resultado de procurar de novo um lembrete já guardado num cartão.
enum ReminderLookup: Equatable, Sendable {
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
    func lists() async -> [ReminderList]
    /// Lança quando o app Lembretes não responde (lista que sumiu, leitura que falhou): lista vazia é só lista vazia.
    func reminders(inList listID: String, includingCompleted: Bool) async throws -> [ReminderSnapshot]
    func lookup(_ snapshot: ReminderSnapshot) async -> ReminderLookup
    func setCompleted(_ completed: Bool, for snapshot: ReminderSnapshot) async throws -> ReminderSnapshot
    func open(_ snapshot: ReminderSnapshot)
    /// Abre o app Lembretes, para a pessoa criar o lembrete lá (não há API pública que abra "novo lembrete").
    func openNativeApp()
}

/// Uma passagem de conferência dos cartões por vez: quem chega com uma em curso deixa UMA pendente (a que roda logo depois) e
/// volta na hora. Ao voltar ao app, "ficar pronto", `didBecomeActive` e `changeCount` disparam juntos, e cada passagem custa uma
/// consulta por cartão.
@MainActor
final class SystemSyncGate {
    private var running = false
    private var pending = false

    func run(_ pass: () async -> Void) async {
        if running {
            pending = true
            return
        }
        running = true
        defer { running = false }
        repeat {
            pending = false
            await pass()
        } while pending
    }

    /// Passagens com mais cartões que isto cedem a linha principal a cada `batchSize` consultas.
    static let batchSize = 10
    static let yieldsAbove = 20
}
