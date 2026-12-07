import AppKit
import MuralKit
import SwiftUI

/// Folha para escolher atalhos do app Atalhos e pôr um cartão de cada no mural. A lista vem pelo Shortcuts Events; o aviso de
/// Automação do macOS só aparece no clique em "Permitir acesso".
struct ShortcutPickerSheet: View {
    let session: BoardWindowSession
    let request: AppSourceRequest
    let provider: any ShortcutsProviding

    @Environment(\.dismiss) private var dismiss
    /// `nil` enquanto a permissão é conferida.
    @State private var access: ShortcutsAccess?
    /// `nil` enquanto a lista não chegou.
    @State private var entries: [ShortcutEntry]?
    @State private var loadFailed = false
    @State private var query = ""
    @State private var chosen: [ShortcutEntry] = []
    @State private var errorMessage: String?

    init(session: BoardWindowSession, request: AppSourceRequest, provider: any ShortcutsProviding = ShortcutsCenter.shared) {
        self.session = session
        self.request = request
        self.provider = provider
    }

    private var appName: String { AppleAppCatalog.shared.displayName(for: .shortcuts) }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: AppleApp.shortcuts.symbol,
                title: String(localized: "Adicionar do app \(appName)", comment: "Título da folha; o valor é o nome do app Atalhos"),
                subtitle: String(
                    localized: "Marque os atalhos que viram cartões no mural.", comment: "Explica como os atalhos marcados viram cartões"))
            Divider()
            content
            if let errorMessage {
                ErrorMessageLabel(errorMessage)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("shortcut-picker-error")
            }
            Divider()
            IntegrationSheetFooter(
                addTitle: String(localized: "Adicionar (\(chosen.count))", comment: "Botão que adiciona a quantidade de atalhos escolhida"),
                addID: "shortcut-picker-add", canAdd: !chosen.isEmpty,
                onCancel: { dismiss() }, onAdd: add
            ) {
                // Sem permissão (ou sem o Shortcuts Events), o link copiado no Atalhos continua servindo.
                Button("Colar link do atalho", action: pasteLink)
                    .accessibilityIdentifier("shortcut-picker-paste")
            }
        }
        .integrationSheetSize()
        .task { access = await provider.authorization() }
        .task(id: access) {
            guard access == .granted, entries == nil, !loadFailed else { return }
            await load()
        }
        // Voltando dos Ajustes do Sistema, a permissão pode ter mudado.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { access = await provider.authorization() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch access {
        case nil:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .notDetermined:
            message(
                String(
                    localized:
                        "Para listar seus atalhos, o macOS vai pedir permissão para o Buvard controlar o Shortcuts Events. O Buvard só lê a lista.",
                    comment: "Explica a permissão de Automação necessária para ler os atalhos"
                )
            ) {
                Button("Permitir acesso") { Task { access = await provider.requestAccess() } }
                    .accessibilityIdentifier("shortcut-picker-allow")
            }
        case .denied:
            message(
                String(
                    localized:
                        "O acesso ao \(appName) está desligado. Ative o Buvard em Ajustes do Sistema › Privacidade e Segurança › Automação, ou cole o link de um atalho.",
                    comment: "Orienta a reativar a automação; o valor é o nome do app e os caminhos usam os nomes oficiais do macOS"
                )
            ) {
                Button("Abrir Ajustes do Sistema…") { SystemSettingsPane.automation.open() }
            }
            .accessibilityIdentifier("shortcut-picker-denied")
        case .unavailable:
            message(
                String(
                    localized:
                        "Não deu para ler os atalhos neste Mac. No \(appName), use Compartilhar › Copiar Link iCloud e cole o link aqui.",
                    comment: "Instrução para compartilhar um link; o valor é o nome do app Atalhos"
                )
            ) {
                Button("Tentar de novo") {
                    access = nil
                    Task { access = await provider.authorization() }
                }
                .accessibilityIdentifier("shortcut-picker-retry")
            }
        case .granted:
            if loadFailed {
                message(String(localized: "Não deu para ler a lista do \(appName).", comment: "Erro ao ler a lista do app Atalhos")) {
                    Button("Tentar de novo") { Task { await load() } }
                        .accessibilityIdentifier("shortcut-picker-retry")
                }
            } else if let entries {
                picker(entries)
            } else {
                ProgressView("Lendo os atalhos…").controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func message<Actions: View>(_ text: String, @ViewBuilder actions: () -> Actions = { EmptyView() }) -> some View {
        VStack(spacing: 14) {
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
            actions()
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }

    private func picker(_ entries: [ShortcutEntry]) -> some View {
        let folders = ShortcutGrouping.folders(entries, query: query)
        return VStack(spacing: 0) {
            IntegrationSearchField(
                prompt: String(localized: "Buscar atalho", comment: "Campo que filtra os atalhos"), text: $query,
                identifier: "shortcut-picker-search")
            if folders.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView(
                        "Nenhum atalho", systemImage: AppleApp.shortcuts.symbol,
                        description: Text("Os atalhos criados no \(appName) aparecem aqui."))
                } else {
                    ContentUnavailableView.search(text: query)
                }
            } else {
                List {
                    ForEach(folders) { folder in
                        Section(folder.name ?? String(localized: "Sem pasta", comment: "Título dos atalhos que não estão numa pasta")) {
                            ForEach(folder.entries) { row($0) }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .dissolvesAtBottomEdge()
                .accessibilityIdentifier("shortcut-picker-list")
            }
        }
    }

    private func row(_ entry: ShortcutEntry) -> some View {
        Toggle(isOn: binding(for: entry)) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(hex: entry.colorHex))
                    .frame(width: 22, height: 22)
                    .overlay {
                        Image(systemName: AppleApp.shortcuts.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .glyphColor(on: Color(hex: entry.colorHex))
                    }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name).lineLimit(1)
                    if let subtitle = entry.subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .toggleStyle(.checkbox)
        .accessibilityLabel(entry.subtitle.map { "\(entry.name), \($0)" } ?? entry.name)
        .accessibilityIdentifier("shortcut-picker-row-\(entry.id)")
    }

    private func binding(for entry: ShortcutEntry) -> Binding<Bool> {
        Binding(
            get: { chosen.contains { $0.id == entry.id } },
            set: { isOn in
                chosen.removeAll { $0.id == entry.id }
                if isOn { chosen.append(entry) }
            })
    }

    private func load() async {
        loadFailed = false
        do {
            entries = try await provider.shortcuts()
        } catch {
            loadFailed = true
        }
    }

    /// Um cartão por atalho marcado, na ordem da marcação, com um desfazer só ("Adicionar Atalhos").
    private func add() {
        let created = session.importAppLinks(chosen.compactMap(\.draft), into: request.folderID, at: request.anchor).count
        if created == 0 {
            show(
                String(
                    localized: "Nenhum atalho foi adicionado: eles já estão no mural, ou o mural é somente leitura.",
                    comment: "Aviso quando nenhum atalho selecionado vira cartão")
            )
        } else if created < chosen.count {
            // Não fecha calada: parte dos marcados não virou cartão.
            let skipped = chosen.count - created
            chosen = []
            show(
                String(
                    localized: "\(skipped) atalhos já estavam no mural ou têm o mesmo nome de outro.",
                    comment: "Quantidade de atalhos ignorados porque já existem ou têm um nome repetido"
                )
            )
        } else {
            dismiss()
        }
    }

    private func pasteLink() {
        guard let draft = AppLinkInput.pasted(for: .shortcuts) else {
            show(
                String(
                    localized: "A área de transferência não tem um link do \(appName).",
                    comment: "Aviso ao colar conteúdo; o valor é o nome do app Atalhos"))
            return
        }
        if let message = session.addAppLink(draft: draft, into: request.folderID, at: request.anchor) {
            show(message)
        } else {
            dismiss()
        }
    }

    private func show(_ message: String) {
        errorMessage = message
        AccessibilityNotification.Announcement(message).post()
    }
}
