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
    /// `nil` = "Todos".
    @State private var selectedCalendarID: String?
    @State private var query = ""
    @State private var chosen: [CalendarEvent] = []

    init(session: BoardWindowSession, folderID: UUID?, anchor: BoardPoint?) {
        self.init(provider: session.calendar) { _ = session.addCalendarEvents($0, into: folderID, at: anchor) }
    }

    init(provider: any CalendarProviding, onPick: @escaping ([CalendarEvent]) -> Void) {
        self.provider = provider
        self.onPick = onPick
        _access = State(initialValue: provider.access)
    }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: AppleApp.calendar.symbol,
                title: "Adicionar do \(AppleAppCatalog.shared.displayName(for: .calendar))",
                subtitle: "Marque os eventos que viram cartões no mural.")
            Divider()
            switch access {
            case .notDetermined:
                message("Para escolher eventos, o Mural precisa de acesso ao app Calendário.", button: "Permitir acesso") {
                    Task { access = await provider.requestAccess() }
                }
                .accessibilityIdentifier("calendar-picker-allow")
            case .denied:
                message(
                    "O acesso ao Calendário está desligado. Ative o Mural em Ajustes do Sistema › Privacidade e Segurança › Calendários.",
                    button: "Abrir Ajustes do Sistema"
                ) {
                    SystemSettingsPane.calendars.open()
                }
                .accessibilityIdentifier("calendar-picker-denied")
            case .restricted:
                Text(RestrictedAccessText.message(for: "app Calendário"))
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
        .frame(minWidth: 440, idealWidth: 520, minHeight: 320, idealHeight: 440)
        .presentationSizing(.form)
        .task(id: access) {
            guard access == .granted else { return }
            events = provider.upcomingEvents(days: 60)
            calendars = provider.calendars()
        }
        // Voltando dos Ajustes do Sistema, a permissão pode ter mudado.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access = provider.access
        }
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
        let days = CalendarEventGrouping.days(events, query: query, calendarID: selectedCalendarID)
        return HStack(spacing: 0) {
            calendarColumn
            Divider()
            eventColumn(days)
        }
    }

    /// Mesmo molde da lista de listas do Lembretes.
    private var calendarColumn: some View {
        List(selection: $selectedCalendarID) {
            Label("Todos", systemImage: "calendar").tag(String?.none)
            ForEach(calendars) { calendar in
                Label {
                    Text(calendar.title)
                } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(Color(hex: calendar.colorHex))
                }
                .tag(String?.some(calendar.id))
            }
        }
        .frame(width: 170)
        .accessibilityIdentifier("calendar-picker-calendars")
    }

    private func eventColumn(_ days: [CalendarEventGrouping.Day]) -> some View {
        VStack(spacing: 0) {
            TextField("Buscar por título", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(10)
                .accessibilityIdentifier("calendar-picker-search")
            if days.isEmpty {
                ContentUnavailableView("Nenhum evento", systemImage: "calendar")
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

    private var footer: some View {
        HStack {
            Spacer()
            Button("Cancelar", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Adicionar (\(chosen.count))") {
                onPick(chosen)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .disabled(chosen.isEmpty)
            .accessibilityIdentifier("calendar-picker-add")
        }
        .padding(12)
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
