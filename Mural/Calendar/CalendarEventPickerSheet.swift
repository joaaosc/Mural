import AppKit
import MuralKit
import SwiftUI

/// Folha para escolher eventos do Calendário e pôr um cartão de cada no mural.
struct CalendarEventPickerSheet: View {
    let provider: any CalendarProviding
    /// Recebe os eventos escolhidos, na ordem da marcação.
    let onPick: ([CalendarEvent]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var access: RemindersAccess
    @State private var events: [CalendarEvent] = []
    @State private var calendars: [CalendarSummary] = []
    /// `allCalendars` = "Todos". Não opcional: o `tag` da lista precisa ter o mesmo tipo da seleção.
    @State private var calendarSelection: String = CalendarEventPickerSheet.allCalendars
    @State private var query = ""
    @State private var chosen: [CalendarEvent] = []
    /// O `changeCount` do Calendário na última leitura: só uma mudança nova dispara outra.
    @State private var seenChanges: Int
    @State private var reloadID = 0

    /// Id fixo da linha "Todos" (nenhum `calendarIdentifier` real tem esse valor).
    nonisolated static let allCalendars = "all"

    /// A seleção da coluna como o filtro do calendário pede: "Todos" é `nil`.
    nonisolated static func calendarID(for selection: String) -> String? { selection == allCalendars ? nil : selection }

    private var calendarID: String? { Self.calendarID(for: calendarSelection) }

    /// Tira da marcação o que a releitura não traz mais (evento apagado ou movido no Calendário). Com um calendário filtrado, só
    /// os marcados DELE entram na conta: os dos outros não foram relidos.
    /// shortcut: o evento que sai da janela de 60 dias ou do corte de 500 também sai da marcação, aceitável enquanto a janela ficar fixa.
    static func pruned(_ chosen: [CalendarEvent], keeping events: [CalendarEvent], calendarID: String?) -> [CalendarEvent] {
        let alive = Set(events.map(\.id))
        return chosen.filter { alive.contains($0.id) || (calendarID != nil && $0.calendarID != calendarID) }
    }

    /// O que dispara a releitura: a permissão e o calendário escolhido.
    private struct ReloadKey: Equatable {
        var access: RemindersAccess
        var selection: String
        var revision: Int
    }

    init(session: BoardWindowSession, folderID: UUID?, anchor: BoardPoint?) {
        self.init(provider: session.calendar) { _ = session.addCalendarEvents($0, into: folderID, at: anchor) }
    }

    init(provider: any CalendarProviding, onPick: @escaping ([CalendarEvent]) -> Void) {
        self.provider = provider
        self.onPick = onPick
        _access = State(initialValue: provider.access)
        _seenChanges = State(initialValue: provider.changeCount)
    }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: AppleApp.calendar.symbol,
                title: String(
                    localized: "Adicionar do app \(AppleAppCatalog.shared.displayName(for: .calendar))",
                    comment: "Título da folha; o valor é o nome do app Calendário"),
                subtitle: String(
                    localized: "Marque os eventos que viram cartões. O cartão fica ligado ao app: o que mudar no evento lá muda no cartão.",
                    comment: "Explica como os cartões acompanham eventos do Calendário"))
            Divider()
            switch access {
            case .notDetermined:
                message(
                    String(
                        localized: "Para escolher eventos, o Buvard precisa de acesso ao app Calendário.",
                        comment: "Aviso antes de pedir acesso aos eventos"),
                    button: String(localized: "Permitir acesso", comment: "Botão que pede acesso ao Calendário")
                ) {
                    Task { access = await provider.requestAccess() }
                }
                .accessibilityIdentifier("calendar-picker-allow")
            case .denied:
                message(
                    String(
                        localized:
                            "O acesso ao Calendário está desligado. Ative o Buvard em Ajustes do Sistema › Privacidade e Segurança › Calendários.",
                        comment: "Orienta a reativar o acesso; use os nomes oficiais dos painéis do macOS no idioma da pessoa"
                    ),
                    button: String(localized: "Abrir Ajustes do Sistema…", comment: "Botão que abre os Ajustes do Sistema")
                ) {
                    SystemSettingsPane.calendars.open()
                }
                .accessibilityIdentifier("calendar-picker-denied")
            case .restricted:
                Text(
                    String(
                        localized:
                            "O acesso ao app Calendário está restrito neste Mac, por Tempo de Uso ou por um perfil de gerenciamento. Não dá para mudar por aqui; fale com quem administra o Mac.",
                        comment:
                            "Aviso quando Tempo de Uso ou um perfil impede o acesso ao Calendário; use o nome oficial do recurso do macOS"
                    )
                )
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .granted:
                picker
            }
            Divider()
            footer
        }
        .integrationSheetSize()
        // O corte de 500 eventos vale DEPOIS do filtro: trocar de calendário relê.
        .task(id: ReloadKey(access: access, selection: calendarSelection, revision: reloadID)) { await reload() }
        // O que a pessoa criou ou mudou no app Calendário aparece com a folha aberta. As mudanças chegam em rajada: espera um instante.
        .task(id: provider.changeCount) {
            guard provider.changeCount != seenChanges else { return }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled else { return }
            reloadID += 1
        }
        // Voltando dos Ajustes do Sistema ou do app Calendário, a permissão e os eventos podem ter mudado.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access = provider.access
            reloadID += 1
        }
    }

    /// Relê eventos e calendários, mantendo a marcação e a busca; as linhas que não mudaram não são recriadas (`id` estável).
    private func reload() async {
        seenChanges = provider.changeCount
        access = provider.access
        guard access == .granted else { return }
        let selection = calendarID
        let updated = await provider.upcomingEvents(days: 60, calendarID: selection)
        let available = await provider.calendars()
        guard !Task.isCancelled, selection == calendarID, provider.access == .granted else { return }
        events = updated
        calendars = available
        chosen = Self.pruned(chosen, keeping: events, calendarID: calendarID)
        // O calendário filtrado pode ter sido apagado no app Calendário: volta para "Todos".
        if calendarID != nil, !calendars.contains(where: { $0.id == calendarSelection }) { calendarSelection = Self.allCalendars }
    }

    private func message(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button(button, action: action)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var picker: some View {
        let days = CalendarEventGrouping.days(events, query: query, calendarID: calendarID)
        return HStack(spacing: 0) {
            calendarColumn
            Divider()
            eventColumn(days)
        }
    }

    /// Mesmo molde da lista de listas do Lembretes.
    private var calendarColumn: some View {
        let repeated = Dictionary(grouping: calendars, by: \.title).filter { $1.count > 1 }.keys
        return List(selection: $calendarSelection) {
            Label("Todos", systemImage: "calendar").tag(Self.allCalendars)
            ForEach(calendars) { calendar in
                // Contas com calendários de mesmo nome: a conta desempata, na linha e no rótulo falado.
                let account = repeated.contains(calendar.title) ? calendar.sourceTitle : nil
                Label {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(calendar.title)
                        if let account { Text(account).font(.caption).foregroundStyle(.secondary) }
                    }
                } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(Color(hex: calendar.colorHex))
                }
                .accessibilityLabel(account.map { "\(calendar.title), \($0)" } ?? calendar.title)
                .tag(calendar.id)
            }
        }
        .scrollContentBackground(.hidden)
        .frame(width: 170)
        .accessibilityIdentifier("calendar-picker-calendars")
    }

    private func eventColumn(_ days: [CalendarEventGrouping.Day]) -> some View {
        VStack(spacing: 0) {
            IntegrationSearchField(
                prompt: String(localized: "Buscar por título", comment: "Campo que filtra os eventos pelo título"), text: $query,
                identifier: "calendar-picker-search")
            if days.isEmpty {
                if events.isEmpty {
                    ContentUnavailableView {
                        Label("Nenhum evento", systemImage: "calendar")
                    } description: {
                        Text("Crie o evento no app Calendário; ele aparece aqui na hora. A lista mostra os próximos 60 dias.")
                    } actions: {
                        Button("Criar no Calendário…") { provider.openNativeApp() }
                            .accessibilityIdentifier("calendar-picker-empty-create")
                    }
                } else {
                    ContentUnavailableView.search(text: query)
                }
            } else {
                List {
                    ForEach(days) { day in
                        Section {
                            ForEach(day.events) { event in
                                row(event)
                            }
                        } header: {
                            Text(CalendarEventFormat.dayHeader(day.date)).font(.headline)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .dissolvesAtBottomEdge()
                .accessibilityIdentifier("calendar-picker-list")
            }
        }
    }

    private func row(_ event: CalendarEvent) -> some View {
        Toggle(isOn: binding(for: event)) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(hex: event.info.calendarColorHex))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(event.title)
                Spacer(minLength: 8)
                Text(CalendarEventFormat.timeText(event.info)).foregroundStyle(.secondary).font(.callout)
            }
        }
        .toggleStyle(.checkbox)
        .accessibilityLabel("\(event.title), \(CalendarEventFormat.timeText(event.info))")
        .accessibilityIdentifier(
            "calendar-picker-event-\(event.info.identifier)-\(Int(event.info.start.timeIntervalSinceReferenceDate))")
    }

    private func binding(for event: CalendarEvent) -> Binding<Bool> {
        Binding(
            get: { chosen.contains { $0.id == event.id } },
            set: { isOn in
                chosen.removeAll { $0.id == event.id }
                if isOn { chosen.append(event) }
            })
    }

    /// Marcados que a coluna escolhida esconde (o botão Adicionar leva todos, como nos Lembretes).
    private var hiddenChosenCount: Int {
        guard let calendarID else { return 0 }
        return chosen.filter { $0.calendarID != calendarID }.count
    }

    private var footer: some View {
        VStack(spacing: 0) {
            if hiddenChosenCount > 0 {
                Text("\(hiddenChosenCount) marcados em outros calendários")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .accessibilityIdentifier("calendar-picker-hidden-chosen")
            }
            IntegrationSheetFooter(
                addTitle: String(localized: "Adicionar (\(chosen.count))", comment: "Botão que adiciona a quantidade de eventos escolhida"),
                addID: "calendar-picker-add", canAdd: !chosen.isEmpty,
                onCancel: { dismiss() },
                onAdd: {
                    onPick(chosen)
                    dismiss()
                },
                leading: {
                    Button("Criar no Calendário…", systemImage: "square.and.pencil") { provider.openNativeApp() }
                        .help("Abre o app Calendário; o evento criado lá aparece nesta lista")
                        .accessibilityIdentifier("calendar-picker-create")
                })
        }
    }
}

extension Color {
    /// Cor `#RRGGBB`; sem valor ou inválido, a cor de destaque do sistema.
    init(hex: String?) {
        let digits = hex?.drop { $0 == "#" } ?? ""
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else {
            self = .accentColor
            return
        }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
