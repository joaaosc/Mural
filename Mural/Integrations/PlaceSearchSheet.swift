import AppKit
import MapKit
import MuralKit
import SwiftUI

/// Folha de busca de lugar (Mapas) e de cidade (Tempo): sugestões à esquerda, prévia do que vira cartão à direita.
struct PlaceSearchSheet: View {
    let session: BoardWindowSession
    let request: AppSourceRequest

    @Environment(\.dismiss) private var dismiss
    @State private var model: PlaceSearchModel
    @State private var errorMessage: String?
    @State private var previewItemID = UUID()
    @FocusState private var isSearchFocused: Bool

    init(session: BoardWindowSession, request: AppSourceRequest, provider: (any PlaceSearchProviding)? = nil) {
        self.session = session
        self.request = request
        _model = State(initialValue: PlaceSearchModel(mode: request.app == .weather ? .city : .place, provider: provider))
    }

    private var app: AppleApp { request.app }
    private var appName: String { AppleAppCatalog.shared.displayName(for: app) }
    private var isCity: Bool { model.mode == .city }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: app.symbol,
                title: "Adicionar do \(appName)",
                subtitle: isCity ? "Busque uma cidade e veja a previsão antes de adicionar." : "Busque um endereço ou lugar e veja no mapa."
            )
            Divider()
            HStack(spacing: 0) {
                searchColumn.frame(width: 240)
                Divider()
                preview.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let message = errorMessage ?? model.statusMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("place-search-error")
            }
            Divider()
            IntegrationSheetFooter(
                addTitle: "Adicionar", addID: "place-search-add", canAdd: model.draft != nil, onCancel: { dismiss() }, onAdd: add
            ) {
                // Leitura explícita, por gesto: ler a área de transferência ao abrir faria o macOS pedir permissão sem contexto.
                Button("Colar link do \(appName)", action: pasteLink)
                    .accessibilityIdentifier("place-search-paste")
                Button("Abrir \(appName)") { AppleAppCatalog.shared.open(app) }
                    .accessibilityIdentifier("place-search-open")
            }
        }
        .frame(minWidth: 440, idealWidth: 560, minHeight: 320, idealHeight: 440)
        .presentationSizing(.form)
        .task {
            isSearchFocused = true
            // Foco pedido durante a animação da folha pode não pegar: pede de novo quando ela assenta.
            try? await Task.sleep(for: .milliseconds(350))
            if !isSearchFocused { isSearchFocused = true }
        }
        .onChange(of: model.selectedID) { errorMessage = nil }
    }

    // MARK: Busca

    private var searchColumn: some View {
        VStack(spacing: 0) {
            TextField(isCity ? "Buscar cidade" : "Buscar lugar", text: $model.query)
                .textFieldStyle(.roundedBorder)
                .focused($isSearchFocused)
                .padding(12)
                .onSubmit { Task { await addFirstOrChosen() } }
                .accessibilityIdentifier("place-search-field")
            suggestionList
        }
    }

    @ViewBuilder
    private var suggestionList: some View {
        if model.suggestions.isEmpty {
            switch model.status {
            case .noResults:
                ContentUnavailableView.search(text: model.query)
            case .searching:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                ContentUnavailableView(
                    isCity ? "Busque uma cidade" : "Busque um lugar", systemImage: "magnifyingglass",
                    description: Text("Digite para ver sugestões."))
            }
        } else {
            List(selection: $model.selectedID) {
                ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(suggestion.title).lineLimit(1)
                        Text(suggestion.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(suggestion.plainTitle), \(suggestion.subtitle)")
                    .accessibilityIdentifier("place-search-row-\(index)")
                }
            }
            .contextMenu(forSelectionType: PlaceSuggestion.ID.self) { _ in
            } primaryAction: { ids in
                guard let id = ids.first else { return }
                Task {
                    await model.select(id)?.value
                    add()
                }
            }
            .accessibilityIdentifier("place-search-list")
        }
    }

    // MARK: Prévia

    @ViewBuilder
    private var preview: some View {
        if let place = model.place, let draft = model.draft {
            if isCity {
                WeatherCard(snapshot: draft.snapshot, title: draft.title ?? "", itemID: previewItemID, model: nil)
                    .environment(\.remoteContentAllowed, true)
                    .frame(width: 240, height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
                Map(initialPosition: .region(MKCoordinateRegion(center: center, latitudinalMeters: 1_500, longitudinalMeters: 1_500))) {
                    Marker(place.name ?? "", coordinate: center)
                }
                .mapControls { MapZoomStepper() }
                .id(place)
            }
        } else {
            Text(isCity ? "Escolha uma cidade" : "Escolha um lugar")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Ações

    private func addFirstOrChosen() async {
        await model.selectFirstIfNeeded()?.value
        add()
    }

    private func add() {
        guard let draft = model.draft else { return }
        create(draft)
    }

    private func create(_ draft: AppLinkDraft) {
        if let message = session.addAppLink(draft: draft, into: request.folderID, at: request.anchor) {
            errorMessage = message
            AccessibilityNotification.Announcement(message).post()
        } else {
            dismiss()
        }
    }

    /// O link copiado daquele app cria o cartão direto; outro conteúdo vira um aviso.
    private func pasteLink() {
        guard let linkApp = app.appLinkApp else { return }
        var text = NSPasteboard.general.string(forType: .string) ?? ""
        if let draft = AppLinkPasteboardReader.drafts(from: .general).first(where: { $0.app == linkApp }) {
            text = draft.url.absoluteString
        }
        if let draft = AppLinkInput.evaluate(text, for: linkApp).draft {
            create(draft)
        } else {
            let message = "A área de transferência não tem um link do \(appName)."
            errorMessage = message
            AccessibilityNotification.Announcement(message).post()
        }
    }
}
