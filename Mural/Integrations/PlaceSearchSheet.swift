import AppKit
import MapKit
import MuralKit
import SwiftUI

/// Folha de busca de lugar (Mapas) e de cidade (Tempo): sugestões à esquerda, prévia do que vira cartão à direita.
struct PlaceSearchSheet: View {
    let session: BoardWindowSession
    let request: AppSourceRequest
    var provider: (any PlaceSearchProviding)?

    /// Criado uma vez: `State(initialValue:)` no `init` recriaria modelo e completer a cada reavaliação do pai.
    @State private var model: PlaceSearchModel?

    init(session: BoardWindowSession, request: AppSourceRequest, provider: (any PlaceSearchProviding)? = nil) {
        self.session = session
        self.request = request
        self.provider = provider
    }

    var body: some View {
        ZStack {
            if let model {
                PlaceSearchContent(session: session, request: request, model: model)
            } else {
                Color.clear.onAppear {
                    model = PlaceSearchModel(mode: request.app == .weather ? .city : .place, provider: provider)
                }
            }
        }
        .integrationSheetSize(minWidth: 560, idealWidth: 600)
    }
}

private struct PlaceSearchContent: View {
    let session: BoardWindowSession
    let request: AppSourceRequest
    @Bindable var model: PlaceSearchModel

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var previewItemID = UUID()
    @State private var addTask: Task<Void, Never>?
    @State private var isAdding = false
    @FocusState private var isListFocused: Bool

    private var app: AppleApp { request.app }
    private var appName: String { AppleAppCatalog.shared.displayName(for: app) }
    private var isCity: Bool { model.mode == .city }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: app.symbol,
                title: String(localized: "Adicionar do app \(appName)", comment: "Título da folha; o valor é o nome do app do sistema"),
                subtitle: isCity
                    ? String(
                        localized: "Busque uma cidade e veja a previsão antes de adicionar.",
                        comment: "Orientação para buscar uma cidade no Tempo")
                    : String(
                        localized: "Busque um endereço ou lugar e veja no mapa.", comment: "Orientação para buscar um endereço no Mapas")
            )
            Divider()
            HStack(spacing: 0) {
                // A coluna de busca acompanha a folha: parte de 240 pt e cresce até 360 pt; o resto vai para o mapa.
                searchColumn.frame(minWidth: 240, idealWidth: 240, maxWidth: 360)
                Divider()
                preview.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let message = errorMessage ?? model.statusMessage {
                ErrorMessageLabel(message)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("place-search-error")
            }
            Divider()
            IntegrationSheetFooter(
                addTitle: String(localized: "Adicionar", comment: "Botão que adiciona o lugar ao mural"),
                addID: "place-search-add", canAdd: model.draft != nil, onCancel: { dismiss() }, onAdd: add
            ) {
                // Leitura explícita, por gesto: ler a área de transferência ao abrir faria o macOS pedir permissão sem contexto.
                Button("Colar link do \(appName)", action: pasteLink)
                    .accessibilityIdentifier("place-search-paste")
                Button("Abrir \(appName)…") { AppleAppCatalog.shared.open(app) }
                    .accessibilityIdentifier("place-search-open")
            }
        }
        .onChange(of: model.selectedID) { errorMessage = nil }
        .onChange(of: model.statusMessage) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
        .onDisappear { addTask?.cancel() }
    }

    // MARK: Busca

    private var searchColumn: some View {
        VStack(spacing: 0) {
            IntegrationSearchField(
                prompt: isCity
                    ? String(localized: "Buscar cidade", comment: "Campo que busca uma cidade no Tempo")
                    : String(localized: "Buscar lugar", comment: "Campo que busca um lugar no Mapas"),
                text: $model.query, identifier: "place-search-field",
                onSubmit: { if model.returnPressed() { add() } },
                onDownArrow: {
                    guard let first = model.suggestions.first else { return .ignored }
                    if model.selectedID == nil { model.select(first.id) }
                    isListFocused = true
                    return .handled
                })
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
            case .busy, .failed:
                // O erro já aparece embaixo; "Digite para ver sugestões" ao lado dele confundiria.
                Color.clear
            default:
                ContentUnavailableView(
                    isCity
                        ? String(localized: "Busque uma cidade", comment: "Instrução quando a busca do Tempo ainda está vazia")
                        : String(localized: "Busque um lugar", comment: "Instrução quando a busca do Mapas ainda está vazia"),
                    systemImage: "magnifyingglass",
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
            .focused($isListFocused)
            .contextMenu(forSelectionType: PlaceSuggestion.ID.self) { _ in
            } primaryAction: { ids in
                guard let id = ids.first else { return }
                let resolving = model.select(id)
                addTask?.cancel()
                addTask = Task {
                    await resolving?.value
                    // Cancelar a folha ou trocar a escolha no meio da espera não cria cartão.
                    guard !Task.isCancelled, model.selectedID == id else { return }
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
                VStack(spacing: 12) {
                    WeatherCard(snapshot: draft.snapshot, title: draft.title ?? "", itemID: previewItemID, model: nil)
                        .environment(\.remoteContentAllowed, true)
                        .frame(width: 240, height: 160)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    if let subtitle = model.selected?.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Text("Cidades: GeoNames (CC BY 4.0)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                placeMap(place)
            }
        } else {
            VStack(spacing: 8) {
                Text(
                    isCity
                        ? String(localized: "Escolha uma cidade", comment: "Estado vazio da prévia do Tempo")
                        : String(localized: "Escolha um lugar", comment: "Estado vazio da prévia do Mapas")
                )
                .foregroundStyle(.secondary)
                if isCity {
                    Text("Cidades: GeoNames (CC BY 4.0)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func placeMap(_ place: PlaceInfo) -> some View {
        let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        return Map(initialPosition: .region(MKCoordinateRegion(center: center, latitudinalMeters: 1_500, longitudinalMeters: 1_500))) {
            Marker(place.name ?? "", coordinate: center)
        }
        .mapControls { MapZoomStepper() }
        .id(place)
    }

    // MARK: Ações

    private func add() {
        guard let draft = model.draft else { return }
        create(draft)
    }

    private func create(_ draft: AppLinkDraft) {
        // Return no campo e o botão padrão disparam as duas ações: só a primeira vale.
        guard !isAdding else { return }
        isAdding = true
        if let message = session.addAppLink(draft: draft, into: request.folderID, at: request.anchor) {
            isAdding = false
            errorMessage = message
            AccessibilityNotification.Announcement(message).post()
        } else {
            dismiss()
        }
    }

    /// O link copiado daquele app cria o cartão direto; outro conteúdo vira um aviso.
    private func pasteLink() {
        guard let linkApp = app.appLinkApp else { return }
        if let draft = AppLinkInput.pasted(for: linkApp) {
            create(draft)
        } else {
            let message = String(
                localized: "A área de transferência não tem um link do \(appName).",
                comment: "Aviso ao colar conteúdo; o valor é o nome do app do sistema"
            )
            errorMessage = message
            AccessibilityNotification.Announcement(message).post()
        }
    }
}
