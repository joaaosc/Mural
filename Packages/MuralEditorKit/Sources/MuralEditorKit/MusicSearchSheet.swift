import AppKit
import MuralKit
import SwiftUI

/// Folha que procura no catálogo do Apple Music a música, o álbum ou a playlist que vai para o texto. Sem acesso ao Apple Music, pede
/// o acesso ou diz onde ligá-lo, como a folha de lembretes.
struct MusicSearchSheet: View {
    /// De onde vêm os resultados.
    let catalog: any EditorMusicCatalog
    /// O nome do app nas frases e a linha de cada resultado.
    let services: any EditorServices
    /// Recebe o item escolhido.
    let onPick: (MusicSnapshot) -> Void

    /// Quanto a busca espera a pessoa parar de digitar.
    private static let typingPause: Duration = .milliseconds(300)

    @Environment(\.dismiss) private var dismiss
    @State private var access: EditorMusicAccess
    @State private var query = ""
    @State private var results: [MusicSnapshot] = []
    @State private var selectedKey: String?
    @State private var isSearching = false
    @State private var failed = false
    @FocusState private var fieldHasFocus: Bool

    init(catalog: any EditorMusicCatalog, services: any EditorServices, onPick: @escaping (MusicSnapshot) -> Void) {
        self.catalog = catalog
        self.services = services
        self.onPick = onPick
        _access = State(initialValue: catalog.access)
    }

    private var selected: MusicSnapshot? {
        results.first { $0.dedupeKey == selectedKey }
    }

    var body: some View {
        VStack(spacing: 0) {
            switch access {
            case .granted: search
            case .notDetermined: notDetermined
            case .denied: denied
            case .restricted: restricted
            }
            Divider()
            footer
        }
        .frame(minWidth: 400, idealWidth: 480, minHeight: 320, idealHeight: 420)
        .presentationSizing(.form)
        .task(id: query) { await runSearch() }
        // Voltando dos Ajustes do Sistema, a permissão pode ter mudado.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access = catalog.access
        }
    }

    // MARK: Sem acesso

    private var notDetermined: some View {
        message("Para procurar músicas, o \(services.appName) precisa de acesso ao Apple Music.", button: "Permitir acesso") {
            Task { access = await catalog.requestAccess() }
        }
    }

    private var denied: some View {
        message(
            "O acesso ao Apple Music está desligado. Ative o \(services.appName) em Ajustes do Sistema › Privacidade e Segurança › "
                + "Mídia e Apple Music.",
            button: "Abrir Ajustes do Sistema"
        ) {
            catalog.openPrivacySettings()
        }
    }

    private var restricted: some View {
        VStack(spacing: 14) {
            Text(RestrictedAccessText.message(for: "Apple Music"))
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

    // MARK: Busca

    private var search: some View {
        VStack(spacing: 0) {
            TextField("Procurar no Apple Music", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($fieldHasFocus)
                .defaultFocus($fieldHasFocus, true)
                .onAppear { fieldHasFocus = true }
                .padding(10)
                .accessibilityIdentifier("music-search-field")
            resultList.frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var resultList: some View {
        if failed {
            ContentUnavailableView(
                "Não foi possível procurar", systemImage: "exclamationmark.triangle",
                description: Text("Confira a conexão e tente de novo."))
        } else if results.isEmpty {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView(
                    "Procurar no Apple Music", systemImage: "music.note",
                    description: Text("Digite o nome de uma música, de um álbum ou de uma playlist."))
            } else if isSearching {
                ProgressView("Procurando…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView.search(text: query)
            }
        } else {
            List(results, id: \.dedupeKey, selection: $selectedKey) { music in
                services.musicSearchRow(for: music)
            }
            .contextMenu(forSelectionType: String.self) { _ in
            } primaryAction: { _ in
                insert()
            }
            .accessibilityIdentifier("music-search-results")
        }
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button("Cancelar", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Inserir", action: insert)
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(selected == nil)
                .help(selected == nil ? "Escolha uma música, um álbum ou uma playlist na lista." : "Inserir o item escolhido")
                .accessibilityIdentifier("music-search-insert")
        }
        .padding(12)
    }

    private func insert() {
        guard let selected else { return }
        onPick(selected)
        dismiss()
    }

    private func runSearch() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        failed = false
        guard access == .granted, !term.isEmpty else {
            results = []
            return
        }
        try? await Task.sleep(for: Self.typingPause)
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            let found = try await catalog.search(term: term)
            guard !Task.isCancelled else { return }
            results = found
            selectedKey = found.first?.dedupeKey
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            failed = true
        }
    }
}

#if DEBUG
/// Um catálogo de mentira, só para as prévias.
private final class PreviewMusicCatalog: EditorMusicCatalog {
    let access = EditorMusicAccess.granted
    func requestAccess() async -> EditorMusicAccess { .granted }
    func search(term: String) async throws -> [MusicSnapshot] {
        [MusicSnapshot(kind: .album, title: "Abbey Road", subtitle: "The Beatles", backgroundHex: "#1f3a5f")]
    }
}

#Preview("Busca de música, claro") {
    MusicSearchSheet(catalog: PreviewMusicCatalog(), services: BasicEditorServices.shared, onPick: { _ in })
        .preferredColorScheme(.light)
}

#Preview("Busca de música, escuro") {
    MusicSearchSheet(catalog: PreviewMusicCatalog(), services: BasicEditorServices.shared, onPick: { _ in })
        .preferredColorScheme(.dark)
}
#endif
