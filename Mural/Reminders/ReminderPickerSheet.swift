import AppKit
import MuralKit
import SwiftUI

/// Filtragem e ordem dos lembretes na folha de escolha. Funções puras, para testar sem tela.
enum ReminderPickerFilter {
    /// Lembretes a mostrar: concluídos só se pedido, busca por título (sem diferenciar maiúsculas
    /// e acentos) e não concluídos primeiro, mantendo a ordem de cada grupo.
    static func visible(_ snapshots: [ReminderSnapshot], query: String, showCompleted: Bool) -> [ReminderSnapshot] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var pending: [ReminderSnapshot] = []
        var completed: [ReminderSnapshot] = []
        for snapshot in snapshots {
            guard
                showCompleted || !snapshot.isCompleted,
                term.isEmpty || snapshot.title.localizedStandardContains(term)
            else { continue }
            if snapshot.isCompleted {
                completed.append(snapshot)
            } else {
                pending.append(snapshot)
            }
        }
        return pending + completed
    }
}

/// O pedido da folha de Lembretes. A pasta é a de quando a folha abriu, como nas folhas dos outros apps (`AppSourceRequest`): a
/// navegação pode mudar enquanto ela está aberta, e o cartão não pode ir parar em outra pasta.
///
/// Só a pasta, e não o ponto do mural: `BoardModel.addReminders` (pacote `MuralKit`) não recebe âncora e posiciona os cartões sozinho.
struct ReminderPickerRequest: Identifiable {
    let id = UUID()
    let folderID: UUID?
}

/// Folha para escolher lembretes do app Lembretes e pôr um cartão de cada no mural.
struct ReminderPickerSheet: View {
    /// De onde vêm as listas e os lembretes.
    let provider: any RemindersProviding
    /// Recebe os lembretes escolhidos, na ordem da marcação.
    let onPick: ([ReminderSnapshot]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var access: RemindersAccess
    @State private var lists: [ReminderList] = []
    @State private var selectedListID: String?
    @State private var loaded: [ReminderSnapshot] = []
    @State private var showCompleted = false
    @State private var query = ""
    /// Escolhidos, na ordem da marcação; vale entre listas.
    @State private var chosen: [ReminderSnapshot] = []
    /// O `changeCount` do app Lembretes na última leitura: só uma mudança nova dispara outra.
    @State private var seenChanges: Int
    /// A última leitura da lista falhou (diferente de a lista estar vazia).
    @State private var loadFailed = false

    /// A folha de um mural aberto: os escolhidos viram cartões de lembrete na pasta de quando ela abriu.
    init(session: BoardWindowSession, request: ReminderPickerRequest) {
        self.init(provider: session.reminders) { _ = session.addReminders($0, into: request.folderID) }
    }

    /// A folha com quem recebe a escolha (o editor de texto embute cada lembrete numa nota).
    init(provider: any RemindersProviding, onPick: @escaping ([ReminderSnapshot]) -> Void) {
        self.provider = provider
        self.onPick = onPick
        _access = State(initialValue: provider.access)
        _seenChanges = State(initialValue: provider.changeCount)
    }

    /// O nome do app (não há `AppleApp` para ele, só para os que viram cartão de app).
    private static let appName = "Lembretes"

    private var visible: [ReminderSnapshot] {
        ReminderPickerFilter.visible(loaded, query: query, showCompleted: showCompleted)
    }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: "checklist.checked", title: Self.appName,
                subtitle:
                    "Marque os lembretes que viram cartões. O cartão fica ligado ao app: concluir no cartão conclui lá, e o que mudar lá muda no cartão."
            )
            Divider()
            switch access {
            case .notDetermined: notDetermined
            case .denied: denied
            case .restricted: restricted
            case .granted: picker
            }
            Divider()
            footer
        }
        .integrationSheetSize()
        .task(id: access) {
            guard access == .granted else { return }
            lists = provider.lists()
            if selectedListID == nil { selectedListID = lists.first?.id }
        }
        .task(id: selectedListID) { await loadSelectedList() }
        // O que a pessoa criou ou mudou no app Lembretes aparece com a folha aberta. As mudanças chegam em rajada: espera um instante.
        .task(id: provider.changeCount) {
            guard provider.changeCount != seenChanges else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await reload()
        }
        // Voltando dos Ajustes do Sistema ou do app Lembretes, a permissão e a lista podem ter mudado.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access = provider.access
            Task { await reload() }
        }
    }

    // MARK: Sem acesso

    private var notDetermined: some View {
        message(
            "Para escolher lembretes, o Buvard precisa de acesso ao app Lembretes.", button: "Permitir acesso"
        ) {
            Task { access = await provider.requestAccess() }
        }
    }

    private var denied: some View {
        message(
            "O acesso ao Lembretes está desligado. Ative o Buvard em Ajustes do Sistema › Privacidade e Segurança › Lembretes.",
            button: "Abrir Ajustes do Sistema…"
        ) {
            SystemSettingsPane.reminders.open()
        }
    }

    private var restricted: some View {
        VStack(spacing: 14) {
            Text(RestrictedAccessText.message(for: "app Lembretes"))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func message(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button(button, action: action)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Escolha

    private var picker: some View {
        let visibleReminders = visible
        return HStack(spacing: 0) {
            List(lists, selection: $selectedListID) { list in
                Label {
                    Text(list.title)
                } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(Color(hex: list.colorHex))
                }
                .tag(list.id)
            }
            .scrollContentBackground(.hidden)
            .frame(width: 170)
            Divider()
            VStack(spacing: 0) {
                IntegrationSearchField(prompt: "Buscar por título", text: $query, identifier: "reminder-picker-search")
                // Numa linha própria: ao lado do campo ele o apertava e o texto de busca saía cortado ("Buscar por títu").
                Toggle("Mostrar concluídos", isOn: $showCompleted)
                    .toggleStyle(.checkbox)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                if visibleReminders.isEmpty {
                    emptyState
                } else {
                    List(visibleReminders, id: \.identifier) { snapshot in
                        Toggle(isOn: binding(for: snapshot)) {
                            Text(snapshot.title).strikethrough(snapshot.isCompleted)
                        }
                        .toggleStyle(.checkbox)
                        .accessibilityLabel(snapshot.title)
                    }
                    .scrollContentBackground(.hidden)
                    .dissolvesAtBottomEdge()
                }
            }
        }
    }

    /// Lista sem lembretes a mostrar: leitura que falhou, lista vazia (com a saída para criar no app) ou só filtrada pela busca.
    @ViewBuilder
    private var emptyState: some View {
        if loadFailed {
            ContentUnavailableView {
                Label("Não foi possível ler os lembretes", systemImage: "exclamationmark.triangle")
            } description: {
                Text("O app \(Self.appName) não respondeu. Tente de novo.")
            } actions: {
                Button("Tentar de novo") { Task { await loadSelectedList() } }
                    .accessibilityIdentifier("reminder-picker-retry")
            }
        } else if loaded.isEmpty {
            ContentUnavailableView {
                Label("Nenhum lembrete", systemImage: "checklist")
            } description: {
                Text("Crie o lembrete no app \(Self.appName); ele aparece aqui na hora.")
            } actions: {
                Button("Criar no \(Self.appName)…") { provider.openNativeApp() }
                    .accessibilityIdentifier("reminder-picker-empty-create")
            }
        } else {
            ContentUnavailableView("Nenhum lembrete", systemImage: "checklist")
        }
    }

    private func binding(for snapshot: ReminderSnapshot) -> Binding<Bool> {
        Binding(
            get: { chosen.contains { $0.identifier == snapshot.identifier } },
            set: { isOn in
                chosen.removeAll { $0.identifier == snapshot.identifier }
                if isOn { chosen.append(snapshot) }
            })
    }

    private var footer: some View {
        IntegrationSheetFooter(
            addTitle: "Adicionar (\(chosen.count))", addID: "reminder-picker-add", canAdd: !chosen.isEmpty,
            onCancel: { dismiss() },
            onAdd: {
                onPick(chosen)
                dismiss()
            },
            leading: {
                Button("Criar no \(Self.appName)…", systemImage: "square.and.pencil") { provider.openNativeApp() }
                    .help("Abre o app \(Self.appName); o lembrete criado lá aparece nesta lista")
                    .accessibilityIdentifier("reminder-picker-create")
            })
    }

    /// Relê as listas e a lista escolhida, mantendo a marcação e a busca. Trocar `loaded` por outro array com os mesmos
    /// identificadores não recria as linhas que não mudaram.
    private func reload() async {
        seenChanges = provider.changeCount
        access = provider.access
        guard access == .granted else { return }
        lists = provider.lists()
        // A lista escolhida pode ter sido apagada no app Lembretes.
        if !lists.contains(where: { $0.id == selectedListID }) { selectedListID = lists.first?.id }
        await loadSelectedList()
    }

    private func loadSelectedList() async {
        guard access == .granted, let id = selectedListID else {
            loaded = []
            return
        }
        do {
            let result = try await provider.reminders(inList: id, includingCompleted: true)
            guard !Task.isCancelled else { return }
            loaded = result
            loadFailed = false
        } catch {
            guard !Task.isCancelled else { return }
            loadFailed = true
        }
    }
}
