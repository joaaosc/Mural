import AppKit
import MuralKit
import SwiftUI

/// Página de um lembrete: título grande, estado, data, prioridade, lista, notas e link.
/// Mostra o último estado guardado; a ligação com o app Lembretes vem depois.
struct ReminderDetailView: View {
    let item: BoardItem
    @Environment(\.readingLayout) private var layout
    @Environment(\.detailTextScale) private var textScale
    @Environment(\.systemProviders) private var providers

    var body: some View {
        let reminder = item.reminder
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(reminder?.title ?? item.title)
                    .detailFont(.largeTitle, weight: .bold)
                    .accessibilityAddTraits(.isHeader)
                    .strikethrough(reminder?.isCompleted == true)
                    .textSelection(.enabled)
                if let reminder {
                    if reminder.isMissing {
                        Label("Apagado no Lembretes", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                    } else if providers.reminders.access != .granted, !reminder.isDetached {
                        // O cartão só mostra o último estado: o caminho para religar o acesso está aqui.
                        SystemAccessPrompt(
                            app: String(
                                localized: "Lembretes", comment: "Nome do app Lembretes da Apple: use o nome oficial no seu idioma"),
                            access: providers.reminders.access, pane: .reminders,
                            deniedMessage: SystemAccessPrompt.remindersDeniedMessage,
                            request: { _ = await providers.reminders.requestAccess() })
                    } else if reminder.isDetached {
                        Label("Importado", systemImage: "tray.and.arrow.down")
                            .foregroundStyle(.secondary)
                    }
                    details(of: reminder)
                    if let notes = reminder.notes, !notes.isEmpty {
                        Text(notes).detailFont(.body, design: .serif).lineSpacing(5).textSelection(.enabled)
                    }
                    if let url = reminder.url {
                        // O endereço vem do snapshot, que pode ser de um .mural alheio: só vira link se for seguro.
                        if ExternalURLPolicy.allowsOpening(url) {
                            Link(url.absoluteString, destination: url).lineLimit(2)
                        } else {
                            Text(url.absoluteString).lineLimit(2).textSelection(.enabled)
                        }
                    }
                }
            }
            // O que não tem fonte própria (avisos, link) cresce junto com ⌘=.
            .detailFont(.body)
            .frame(maxWidth: layout.formWidth(scale: textScale), alignment: .leading)
            .padding(.top, 100)
            .padding(.bottom, 110)
            .padding(.horizontal, 40)
            .frame(maxWidth: .infinity)
        }
        .discreetScrollIndicators()
    }

    private func details(of reminder: ReminderSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                reminder.isCompleted ? "Concluído" : "A fazer",
                systemImage: reminder.isCompleted ? "checkmark.circle.fill" : "circle")
            if let due = reminder.dueDescription() {
                // O atraso é dito por texto e ícone, não só pela cor (como no cartão).
                Label(
                    due.isOverdue
                        ? String(
                            localized: "Atrasado, \(due.text)", comment: "Prazo vencido de um lembrete; o valor é a data, como Ontem, 09:00"
                        )
                        : due.text,
                    systemImage: due.isOverdue ? "exclamationmark.circle.fill" : "calendar"
                )
                .foregroundStyle(due.isOverdue ? Color.red : .primary)
            }
            if let name = reminder.priorityName {
                Label("Prioridade \(name.lowercased())", systemImage: "exclamationmark")
            }
            if !reminder.listTitle.isEmpty {
                Label {
                    Text(reminder.listTitle)
                } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(reminder.listColor)
                }
            }
        }
        .detailFont(.callout)
    }
}
