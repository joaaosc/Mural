import MuralKit
import SwiftUI

/// Texto da data de um lembrete, em português. Funções puras: o relógio e o calendário entram por parâmetro.
enum ReminderDueText {
    /// "Hoje, 14:00", "Amanhã", "seg., 3 nov." (com o ano quando não é o atual). Sem hora quando `hasTime` é falso.
    static func text(for date: Date, hasTime: Bool, now: Date, calendar: Calendar) -> String {
        let time = hasTime ? format("HH:mm", date, calendar) : nil
        let day: String
        if calendar.isDate(date, inSameDayAs: now) {
            day = "Hoje"
        } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            day = "Amanhã"
        } else {
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            day = format(sameYear ? "EEE, d MMM" : "EEE, d MMM y", date, calendar)
        }
        return time.map { "\(day), \($0)" } ?? day
    }

    /// Passou do prazo: com hora, o instante já ficou para trás; sem hora, o dia já acabou.
    static func isOverdue(_ date: Date, hasTime: Bool, now: Date, calendar: Calendar) -> Bool {
        hasTime ? date < now : calendar.startOfDay(for: date) < calendar.startOfDay(for: now)
    }

    /// Um formatador por padrão, criado na primeira vez: criar `DateFormatter` é caro. Todos os chamadores rodam no ator principal.
    private static var formatters: [String: DateFormatter] = [:]

    private static func format(_ pattern: String, _ date: Date, _ calendar: Calendar) -> String {
        let formatter: DateFormatter
        if let cached = formatters[pattern] {
            formatter = cached
        } else {
            formatter = DateFormatter()
            formatter.locale = Locale(identifier: "pt_BR")
            formatter.dateFormat = pattern
            formatters[pattern] = formatter
        }
        if formatter.calendar != calendar { formatter.calendar = calendar }
        if formatter.timeZone != calendar.timeZone { formatter.timeZone = calendar.timeZone }
        return formatter.string(from: date)
    }
}

extension ReminderSnapshot {
    /// Marca de prioridade como no Lembretes: `!!!` alta (1 a 4), `!!` média (5), `!` baixa (6 a 9); nada sem prioridade.
    var priorityMark: String? {
        switch priority {
        case 1...4: "!!!"
        case 5: "!!"
        case 6...9: "!"
        default: nil
        }
    }

    /// Nome da prioridade por extenso.
    var priorityName: String? {
        switch priority {
        case 1...4: "Alta"
        case 5: "Média"
        case 6...9: "Baixa"
        default: nil
        }
    }

    /// Cor da lista (`#RRGGBB`); sem ela ou com valor inválido, a cor de destaque do sistema.
    var listColor: Color {
        let digits = listColorHex?.drop { $0 == "#" } ?? ""
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return .accentColor }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    /// Data para mostrar e se já passou do prazo (só vale para lembrete pendente).
    func dueDescription(now: Date = .now, calendar: Calendar = .current) -> (text: String, isOverdue: Bool)? {
        guard let dueDate else { return nil }
        return (
            ReminderDueText.text(for: dueDate, hasTime: dueHasTime, now: now, calendar: calendar),
            !isCompleted && ReminderDueText.isOverdue(dueDate, hasTime: dueHasTime, now: now, calendar: calendar)
        )
    }
}

/// Lembrete em miniatura: bolinha na cor da lista, título, data, lista e prioridade.
/// As fontes são fixas, como nas outras miniaturas.
struct ReminderCard: View {
    let reminder: ReminderSnapshot
    var now: Date = Self.currentMinute()
    /// "Sem acesso ao Lembretes" quando a permissão foi negada: o cartão mostra o último estado e diz por que não acompanha o app.
    var accessNotice: String?

    /// Instante atual truncado ao minuto: o valor padrão não muda a cada construção da view, só a cada minuto.
    static func currentMinute() -> Date {
        Date(timeIntervalSinceReferenceDate: (Date.now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            checkmark
            VStack(alignment: .leading, spacing: 3) {
                Text(reminder.title)
                    .font(CardType.title)
                    .strikethrough(reminder.isCompleted)
                    .foregroundStyle(reminder.isCompleted ? .secondary : .primary)
                    .lineLimit(2)
                status
                Spacer(minLength: 0)
                listRow
            }
        }
        .paperSheet()
        // A faixa "Apagado no Lembretes" com o botão de apagar vem do `CardButton`.
        .dimmedWhenMissing(reminder.isMissing)
    }

    private var checkmark: some View {
        Circle()
            .strokeBorder(reminder.isMissing ? Color.secondary : reminder.listColor, lineWidth: 1)
            .background(Circle().fill(reminder.isCompleted && !reminder.isMissing ? reminder.listColor : .clear))
            .overlay {
                if reminder.isCompleted {
                    Image(systemName: "checkmark").font(.system(size: 7, weight: .bold)).foregroundStyle(.white)
                }
            }
            .frame(width: 14, height: 14)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var status: some View {
        if reminder.isMissing {
            Text("Apagado no Lembretes").font(CardType.caption.weight(.medium)).foregroundStyle(.secondary)
        } else if let accessNotice, !reminder.isDetached {
            Label(accessNotice, systemImage: "lock.fill").font(CardType.caption.weight(.medium)).foregroundStyle(.secondary)
        } else {
            HStack(spacing: 3) {
                if reminder.isDetached {
                    Text("Importado").font(CardType.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                if let due = reminder.dueDescription(now: now) {
                    // O atraso é dito pelo ícone, não só pela cor: o vermelho sobre o papel não alcança o contraste.
                    HStack(spacing: 2) {
                        if due.isOverdue {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                        }
                        Text(due.text).foregroundStyle(due.isOverdue ? .primary : .secondary)
                    }
                    .font(CardType.caption.weight(.medium))
                }
                if let mark = reminder.priorityMark {
                    Text(mark).font(CardType.caption.weight(.bold)).foregroundStyle(.primary)
                }
            }
        }
    }

    @ViewBuilder
    private var listRow: some View {
        if !reminder.listTitle.isEmpty {
            HStack(spacing: 3) {
                Circle().fill(reminder.listColor).frame(width: 6, height: 6)
                Text(reminder.listTitle).font(CardType.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

#if DEBUG
private enum ReminderPreviewData {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static func snapshot(
        _ title: String, due: TimeInterval?, completed: Bool = false, missing: Bool = false, priority: Int = 0
    ) -> ReminderSnapshot {
        ReminderSnapshot(
            identifier: title, title: title, dueDate: due.map { now.addingTimeInterval($0) }, dueHasTime: true,
            isCompleted: completed, priority: priority, listTitle: "Casa", listColorHex: "#FF9500", isMissing: missing)
    }
    static let all = [
        snapshot("Comprar pão e leite", due: 3_600, priority: 1),
        snapshot("Pagar o condomínio", due: -90_000),
        snapshot("Ligar para o dentista", due: -3_600, completed: true),
        snapshot("Revisar a planta", due: nil, missing: true),
    ]
}

private struct ReminderCardRow: View {
    var body: some View {
        HStack(spacing: 16) {
            ForEach(ReminderPreviewData.all, id: \.identifier) { reminder in
                ReminderCard(reminder: reminder, now: ReminderPreviewData.now).frame(width: 240, height: 120)
            }
        }
        .padding(24)
        .background(Theme.canvas)
    }
}

#Preview("Estados, claro", traits: .fixedLayout(width: 720, height: 150)) {
    ReminderCardRow().preferredColorScheme(.light)
}

#Preview("Estados, escuro", traits: .fixedLayout(width: 720, height: 150)) {
    ReminderCardRow().preferredColorScheme(.dark)
}
#endif
