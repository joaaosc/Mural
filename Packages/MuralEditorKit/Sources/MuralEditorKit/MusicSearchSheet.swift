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

    private enum SearchFailure: Equatable {
        case generic
        case regionUnavailable
    }

    @Environment(\.dismiss) private var dismiss
    @State private var access: EditorMusicAccess
    @State private var query = ""
    @State private var results: [MusicSnapshot] = []
    @State private var selectedKey: String?
    @State private var isSearching = false
    @State private var failure: SearchFailure?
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
        .presentationSizing(.fitted)
        .task(id: query) { await runSearch() }
        // Voltando dos Ajustes do Sistema, a permissão pode ter mudado.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access = catalog.access
        }
    }

    // MARK: Sem acesso

    private var notDetermined: some View {
        message(
            String(
                localized: "Para procurar músicas, o \(services.appName) precisa de acesso ao Apple Music.", bundle: #bundle,
                comment:
                    "Folha de busca de música sem a permissão decidida. O valor é o nome do app (Buvard ou Editor do Buvard). Apple Music é o nome do app da Apple."
            ),
            button: String(
                localized: "Permitir acesso", bundle: #bundle, comment: "Botão que pede ao macOS a permissão de acesso ao Apple Music.")
        ) {
            Task { access = await catalog.requestAccess() }
        }
    }

    private var denied: some View {
        message(
            String(
                localized:
                    "O acesso ao Apple Music está desligado. Ative o \(services.appName) em Ajustes do Sistema › Privacidade e Segurança › Mídia e Apple Music.",
                bundle: #bundle,
                comment:
                    "Folha de busca de música com a permissão negada. O valor é o nome do app. O caminho depois de 'Ative' é o do macOS: use os nomes oficiais do macOS no seu idioma (Ajustes do Sistema, Privacidade e Segurança, Mídia e Apple Music)."
            ),
            button: String(
                localized: "Abrir Ajustes do Sistema", bundle: #bundle,
                comment: "Botão que abre os Ajustes do Sistema do macOS. Use o nome oficial do app no seu idioma.")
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
            TextField(
                String(
                    localized: "Procurar no Apple Music", bundle: #bundle,
                    comment: "Campo de busca de músicas, álbuns e playlists. Apple Music é o nome do app da Apple."),
                text: $query
            )
            .textFieldStyle(.bordered)
            .textInputBorderShape(.roundedRectangle)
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
        if failure == .regionUnavailable {
            ContentUnavailableView(
                String(
                    localized: "Apple Music indisponível nesta região", bundle: #bundle,
                    comment: "Título quando o catálogo do Apple Music não está disponível na região da conta."),
                systemImage: "globe",
                description: Text(
                    "O Apple Music não está disponível para a região desta conta.", bundle: #bundle,
                    comment: "Descrição quando o catálogo do Apple Music não está disponível na região da conta."))
        } else if failure == .generic {
            ContentUnavailableView(
                String(
                    localized: "Não foi possível procurar", bundle: #bundle,
                    comment: "Título quando a busca de músicas falhou."),
                systemImage: "exclamationmark.triangle",
                description: Text("Confira a conexão e tente de novo.", bundle: #bundle, comment: "Dica quando a busca de músicas falhou."))
        } else if results.isEmpty {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView(
                    String(
                        localized: "Procurar no Apple Music", bundle: #bundle,
                        comment: "Campo de busca de músicas, álbuns e playlists. Apple Music é o nome do app da Apple."),
                    systemImage: "music.note",
                    description: Text(
                        "Digite o nome de uma música, de um álbum ou de uma playlist.", bundle: #bundle,
                        comment: "Dica da busca de músicas ainda sem nada digitado."))
            } else if isSearching {
                ProgressView(
                    String(localized: "Procurando…", bundle: #bundle, comment: "Indicador de que a busca de músicas está em andamento.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            Button(
                String(localized: "Cancelar", bundle: #bundle, comment: "Botão que fecha a busca de músicas sem inserir nada."),
                role: .cancel
            ) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button(String(localized: "Inserir", bundle: #bundle, comment: "Botão que insere no texto a música escolhida."), action: insert)
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(selected == nil)
                .help(
                    selected == nil
                        ? String(
                            localized: "Escolha uma música, um álbum ou uma playlist na lista.", bundle: #bundle,
                            comment: "Dica do botão Inserir da busca de músicas quando nada foi escolhido.")
                        : String(
                            localized: "Inserir o item escolhido", bundle: #bundle,
                            comment: "Dica do botão Inserir da busca de músicas quando há um item escolhido.")
                )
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
        failure = nil
        guard access == .granted, !term.isEmpty else {
            results = []
            return
        }
        do { try await Task.sleep(for: Self.typingPause) } catch { return }
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            let found = try await catalog.search(term: term)
            guard !Task.isCancelled else { return }
            results = found
            selectedKey = found.first?.dedupeKey
        } catch EditorMusicSearchError.regionUnavailable {
            guard !Task.isCancelled else { return }
            results = []
            failure = .regionUnavailable
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            failure = .generic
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
