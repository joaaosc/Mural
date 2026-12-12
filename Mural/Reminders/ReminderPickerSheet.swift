import AppKit
import MuralKit
import Observation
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

    /// Por que a lista visível ficou vazia, havendo lembretes lidos.
    enum EmptyReason: Equatable {
        /// A busca não achou nada.
        case search
        /// Só há concluídos e eles estão ocultos: quantos.
        case completedHidden(Int)
        case none
    }

    static func emptyReason(_ snapshots: [ReminderSnapshot], query: String, showCompleted: Bool) -> EmptyReason {
        guard !snapshots.isEmpty else { return .none }
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .search }
        let hidden = showCompleted ? 0 : snapshots.filter(\.isCompleted).count
        return hidden > 0 ? .completedHidden(hidden) : .none
    }

    /// Rótulo falado da linha: o risco no título não chega à voz, então o estado entra no texto.
    static func spokenTitle(_ snapshot: ReminderSnapshot) -> String {
        snapshot.isCompleted
            ? String(localized: "\(snapshot.title), concluído", comment: "O valor é o título do lembrete concluído")
            : snapshot.title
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

/// O que a folha de Lembretes lê e marca, fora da view para o teste poder atrasar uma leitura e ver que ela não vale mais.
@MainActor
@Observable
final class ReminderPickerLoader {
    let provider: any RemindersProviding
    var lists: [ReminderList] = []
    var selectedListID: String?
    /// Os lembretes da lista `loadedListID`: nunca de outra lista.
    private(set) var loaded: [ReminderSnapshot] = []
    private(set) var loadedListID: String?
    /// A última leitura da lista falhou (diferente de a lista estar vazia).
    private(set) var loadFailed = false
    /// Escolhidos, na ordem da marcação; vale entre listas.
    var chosen: [ReminderSnapshot] = []
    /// Uma por leitura: a que termina depois de outra mais nova não grava nada.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var listsGeneration = 0

    init(provider: any RemindersProviding) { self.provider = provider }

    /// Relê as listas; a escolhida pode ter sido apagada no app Lembretes.
    func refreshLists() async {
        listsGeneration += 1
        let request = listsGeneration
        let current = await provider.lists()
        guard !Task.isCancelled, request == listsGeneration, provider.access == .granted else { return }
        lists = current
        if !lists.contains(where: { $0.id == selectedListID }) { selectedListID = lists.first?.id }
    }

    /// Sem acesso, nada do que foi lido vale (nem o aviso de falha).
    func reset() {
        listsGeneration += 1
        generation += 1
        lists = []
        loaded = []
        loadedListID = nil
        loadFailed = false
    }

    /// Lê a lista escolhida. Depois do `await` a escolha pode ter mudado ou outra leitura ter começado: então o resultado é descartado.
    func load() async {
        guard let id = selectedListID else {
            loaded = []
            loadedListID = nil
            return
        }
        generation += 1
        let mine = generation
        let result: Result<[ReminderSnapshot], Error>
        do {
            result = .success(try await provider.reminders(inList: id, includingCompleted: true))
        } catch {
            result = .failure(error)
        }
        guard mine == generation, selectedListID == id else { return }
        switch result {
        case .success(let snapshots):
            // Marcado que sumiu da lista relida some da marcação; a marcação de outras listas fica (só se relê esta).
            if loadedListID == id {
                let gone = Set(loaded.map(\.identifier)).subtracting(snapshots.map(\.identifier))
                chosen.removeAll { gone.contains($0.identifier) }
            }
            loaded = snapshots
            loadedListID = id
            loadFailed = false
        case .failure:
            // Falhou numa lista que não é a mostrada: não deixar os lembretes da outra sob o título desta.
            if loadedListID != id {
                loaded = []
                loadedListID = id
            }
            loadFailed = true
        }
    }
}

/// Folha para escolher lembretes do app Lembretes e pôr um cartão de cada no mural.
struct ReminderPickerSheet: View {
    /// De onde vêm as listas e os lembretes.
    let provider: any RemindersProviding
    /// Recebe os lembretes escolhidos, na ordem da marcação.
    let onPick: ([ReminderSnapshot]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var access: RemindersAccess
    @State private var loader: ReminderPickerLoader
    @State private var showCompleted = false
    @State private var query = ""
    /// O `changeCount` do app Lembretes na última leitura: só uma mudança nova dispara outra.
    @State private var seenChanges: Int
    /// A releitura ao voltar ao app: uma só por vez, cancelada ao sair ou ao chegar outra.
    @State private var returnTask: Task<Void, Never>?

    /// A folha de um mural aberto: os escolhidos viram cartões de lembrete na pasta de quando ela abriu.
    init(session: BoardWindowSession, request: ReminderPickerRequest) {
        self.init(provider: session.reminders) { _ = session.addReminders($0, into: request.folderID) }
    }

    /// A folha com quem recebe a escolha (o editor de texto embute cada lembrete numa nota).
    init(provider: any RemindersProviding, onPick: @escaping ([ReminderSnapshot]) -> Void) {
        self.provider = provider
        self.onPick = onPick
        _access = State(initialValue: provider.access)
        _loader = State(initialValue: ReminderPickerLoader(provider: provider))
        _seenChanges = State(initialValue: provider.changeCount)
    }

    /// O nome do app (não há `AppleApp` para ele, só para os que viram cartão de app).
    private static var appName: String {
        String(localized: "Lembretes", comment: "Nome do app Lembretes da Apple: use o nome oficial no seu idioma")
    }

    private var visible: [ReminderSnapshot] {
        ReminderPickerFilter.visible(loader.loaded, query: query, showCompleted: showCompleted)
    }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: "checklist.checked",
                title: String(localized: "Adicionar do app Lembretes", comment: "Título da folha que importa lembretes"),
                subtitle: String(
                    localized:
                        "Marque os lembretes que viram cartões. O cartão fica ligado ao app: concluir no cartão conclui lá, e o que mudar lá muda no cartão.",
                    comment: "Explica como os cartões acompanham lembretes"
                )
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
            guard access == .granted else {
                loader.reset()
                return
            }
            await loader.refreshLists()
        }
        .task(id: loader.selectedListID) { await loader.load() }
        // O que a pessoa criou ou mudou no app Lembretes aparece com a folha aberta. As mudanças chegam em rajada: espera um instante.
        .task(id: provider.changeCount) {
            guard provider.changeCount != seenChanges else { return }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled else { return }
            await reload()
        }
        // Voltando dos Ajustes do Sistema ou do app Lembretes, a permissão e a lista podem ter mudado.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access = provider.access
            returnTask?.cancel()
            returnTask = Task { await reload() }
        }
        .onDisappear { returnTask?.cancel() }
        .onChange(of: loader.loadFailed) { _, failed in
            if failed {
                AccessibilityNotification.Announcement(
                    String(localized: "Não foi possível ler os lembretes", comment: "Aviso falado quando a leitura dos lembretes falha")
                ).post()
            }
        }
    }

    // MARK: Sem acesso

    private var notDetermined: some View {
        message(
            String(
                localized: "Para escolher lembretes, o Buvard precisa de acesso ao app Lembretes.",
                comment: "Aviso antes de pedir acesso aos lembretes"),
            button: String(localized: "Permitir acesso", comment: "Botão que pede acesso ao Lembretes")
        ) {
            Task { access = await provider.requestAccess() }
        }
    }

    private var denied: some View {
        message(
            String(
                localized:
                    "O acesso ao Lembretes está desligado. Ative o Buvard em Ajustes do Sistema › Privacidade e Segurança › Lembretes.",
                comment: "Orienta a reativar o acesso; use os nomes oficiais dos painéis do macOS no idioma da pessoa"
            ),
            button: String(localized: "Abrir Ajustes do Sistema…", comment: "Botão que abre os Ajustes do Sistema")
        ) {
            SystemSettingsPane.reminders.open()
        }
    }

    private var restricted: some View {
        VStack(spacing: 14) {
            Text(
                String(
                    localized:
                        "O acesso ao app Lembretes está restrito neste Mac, por Tempo de Uso ou por um perfil de gerenciamento. Não dá para mudar por aqui; fale com quem administra o Mac.",
                    comment: "Aviso quando Tempo de Uso ou um perfil impede o acesso ao Lembretes; use o nome oficial do recurso do macOS"
                )
            )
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
            List(loader.lists, selection: $loader.selectedListID) { list in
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
                IntegrationSearchField(
                    prompt: String(localized: "Buscar por título", comment: "Campo que filtra os lembretes pelo título"), text: $query,
                    identifier: "reminder-picker-search")
                if loader.loadFailed && !loader.loaded.isEmpty { staleListNotice }
                if loader.loadedListID != loader.selectedListID {
                    // Antes da primeira leitura da lista: sem isto aparecia "Nenhum lembrete".
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if visibleReminders.isEmpty {
                    emptyState
                } else {
                    List(visibleReminders, id: \.identifier) { snapshot in
                        Toggle(isOn: binding(for: snapshot)) {
                            Text(snapshot.title).strikethrough(snapshot.isCompleted)
                        }
                        .toggleStyle(.checkbox)
                        .accessibilityLabel(ReminderPickerFilter.spokenTitle(snapshot))
                    }
                    .scrollContentBackground(.hidden)
                    .dissolvesAtBottomEdge()
                }
            }
        }
    }

    /// A releitura falhou e a lista mostrada é a da leitura anterior: avisa, para ela não passar por atual.
    private var staleListNotice: some View {
        HStack(spacing: 8) {
            Label("Não foi possível atualizar; esta é a lista de antes.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Tentar de novo") { Task { await loader.load() } }
                .controlSize(.small)
                .accessibilityIdentifier("reminder-picker-retry-stale")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    /// Lista sem lembretes a mostrar: leitura que falhou, lista vazia (com a saída para criar no app) ou só filtrada pela busca.
    @ViewBuilder
    private var emptyState: some View {
        if loader.loadFailed && loader.loaded.isEmpty {
            ContentUnavailableView {
                Label("Não foi possível ler os lembretes", systemImage: "exclamationmark.triangle")
            } description: {
                Text("O app \(Self.appName) não respondeu. Tente de novo.")
            } actions: {
                Button("Tentar de novo") { Task { await loader.load() } }
                    .accessibilityIdentifier("reminder-picker-retry")
            }
        } else if loader.loaded.isEmpty {
            ContentUnavailableView {
                Label("Nenhum lembrete", systemImage: "checklist")
            } description: {
                Text("Crie o lembrete no app \(Self.appName); ele aparece aqui na hora.")
            } actions: {
                Button("Criar no \(Self.appName)…") { provider.openNativeApp() }
                    .accessibilityIdentifier("reminder-picker-empty-create")
            }
        } else {
            switch ReminderPickerFilter.emptyReason(loader.loaded, query: query, showCompleted: showCompleted) {
            case .search:
                ContentUnavailableView.search(text: query)
            case .completedHidden(let count):
                ContentUnavailableView {
                    Label("\(count) concluídos ocultos", systemImage: "checklist.checked")
                } actions: {
                    Button("Mostrar concluídos") { showCompleted = true }
                        .accessibilityIdentifier("reminder-picker-show-completed")
                }
            case .none:
                ContentUnavailableView("Nenhum lembrete", systemImage: "checklist")
            }
        }
    }

    private func binding(for snapshot: ReminderSnapshot) -> Binding<Bool> {
        Binding(
            get: { loader.chosen.contains { $0.identifier == snapshot.identifier } },
            set: { isOn in
                loader.chosen.removeAll { $0.identifier == snapshot.identifier }
                if isOn { loader.chosen.append(snapshot) }
            })
    }

    private var footer: some View {
        IntegrationSheetFooter(
            addTitle: String(
                localized: "Adicionar (\(loader.chosen.count))", comment: "Botão que adiciona a quantidade de lembretes escolhida"),
            addID: "reminder-picker-add", canAdd: !loader.chosen.isEmpty,
            onCancel: { dismiss() },
            onAdd: {
                onPick(loader.chosen)
                dismiss()
            },
            leading: {
                VStack(alignment: .leading, spacing: 8) {
                    if access == .granted {
                        Toggle("Mostrar concluídos", isOn: $showCompleted)
                            .toggleStyle(.checkbox)
                    }
                    Button("Criar no \(Self.appName)…", systemImage: "square.and.pencil") { provider.openNativeApp() }
                        .help("Abre o app \(Self.appName); o lembrete criado lá aparece nesta lista")
                        .accessibilityIdentifier("reminder-picker-create")
                }
            })
    }

    /// Relê as listas e a lista escolhida, mantendo a marcação e a busca. Trocar `loaded` por outro array com os mesmos
    /// identificadores não recria as linhas que não mudaram.
    private func reload() async {
        seenChanges = provider.changeCount
        access = provider.access
        guard access == .granted else {
            loader.reset()
            return
        }
        await loader.refreshLists()
        await loader.load()
    }
}
