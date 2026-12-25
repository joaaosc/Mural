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
    @State private var cameraPosition: MapCameraPosition = .automatic
    /// Altura natural dos campos de autoria; antes da primeira medida, a do conjunto mais comum.
    @State private var fieldsHeight: CGFloat = 150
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
                // No modo manual ela fica parada: o cartão sai do que está escrito à direita, e um clique na lista o criaria.
                searchColumn.frame(minWidth: 240, idealWidth: 240, maxWidth: 360).disabled(model.isManualEntry)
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
                if !isCity {
                    Button(
                        model.isManualEntry
                            ? String(localized: "Voltar à busca", comment: "Volta para a busca no Mapas")
                            : String(localized: "Adicionar manualmente", comment: "Cria um lugar sem buscar no Mapas")
                    ) {
                        addTask?.cancel()
                        model.isManualEntry.toggle()
                        errorMessage = nil
                    }
                    .accessibilityIdentifier("place-search-manual")
                }
                // Leitura explícita, por gesto: ler a área de transferência ao abrir faria o macOS pedir permissão sem contexto.
                Button("Colar link do \(appName)", action: pasteLink)
                    .accessibilityIdentifier("place-search-paste")
                Button("Abrir \(appName)…") { AppleAppCatalog.shared.open(app) }
                    .accessibilityIdentifier("place-search-open")
            }
        }
        .onChange(of: model.selectedID) { errorMessage = nil }
        .onChange(of: model.place) { _, newPlace in
            guard !isCity, let newPlace else { return }
            let center = CLLocationCoordinate2D(latitude: newPlace.latitude, longitude: newPlace.longitude)
            cameraPosition = .region(MKCoordinateRegion(center: center, latitudinalMeters: 1_500, longitudinalMeters: 1_500))
        }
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
                    guard !Task.isCancelled, !model.isManualEntry, model.selectedID == id else { return }
                    add()
                }
            }
            .accessibilityIdentifier("place-search-list")
        }
    }

    // MARK: Prévia

    @ViewBuilder
    private var preview: some View {
        if isCity {
            cityPreview
        } else if model.isManualEntry {
            manualPlaceForm
        } else {
            placeSearchPreview
        }
    }

    @ViewBuilder
    private var cityPreview: some View {
        if let draft = model.draft {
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
            VStack(spacing: 8) {
                Text("Escolha uma cidade")
                    .foregroundStyle(.secondary)
                Text("Cidades: GeoNames (CC BY 4.0)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Painel direito do Mapas: `Map` sempre visível desde a abertura (Anexo 6 §2.4), seguido pelos campos de autoria pessoal.
    private var placeSearchPreview: some View {
        VStack(spacing: 0) {
            Map(position: $cameraPosition) {
                if let mapItem = model.resolvedMapItem {
                    Marker(item: mapItem)
                        .mapItemDetailSelectionAccessory(.automatic)
                } else if let place = model.place {
                    let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
                    Marker(place.name ?? "", coordinate: center)
                }
            }
            .mapControls { MapZoomStepper() }
            .frame(minHeight: 170, maxHeight: .infinity)

            if model.resolution != nil {
                Divider()
                // O mapa fica com o que sobra (no mínimo 170 pt); se nem assim os campos cabem, eles rolam.
                ScrollView {
                    placeAuthorshipFields.onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        fieldsHeight = $0
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: fieldsHeight)
                .layoutPriority(1)
            }
        }
    }

    private var placeAuthorshipFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.requiresManualReference {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Endereço ou referência a guardar")
                        .font(.caption.weight(.medium))
                    TextField("Ex.: Rua Augusta, 1500 — São Paulo", text: $model.manualReference)
                        .textFieldStyle(.bordered)
                        .textInputBorderShape(.roundedRectangle)
                        .accessibilityLabel("Endereço ou referência a guardar")
                        .accessibilityIdentifier("place-manual-reference")
                    if model.showsShortReferenceWarning {
                        Text("Informe um endereço ou referência completa para encontrar este lugar depois.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Nome no mural")
                        .font(.caption.weight(.medium))
                    Spacer()
                    if !model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("Usar o que digitei") { model.useTypedQueryAsTitle() }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
                TextField("Ex.: Hotel em Quioto, Museu, Almoço dia 2…", text: $model.customTitle)
                    .textFieldStyle(.bordered)
                    .textInputBorderShape(.roundedRectangle)
                    .accessibilityLabel("Nome no mural")
                    .accessibilityIdentifier("place-custom-title")
                Text("Aparece também sem internet")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Nota pessoal")
                    .font(.caption.weight(.medium))
                TextField("Opcional (horário, reserva, dica…)", text: $model.personalNote)
                    .textFieldStyle(.bordered)
                    .textInputBorderShape(.roundedRectangle)
                    .accessibilityLabel("Nota pessoal")
                    .accessibilityIdentifier("place-personal-note")
            }
        }
        .padding(12)
    }

    /// Flow 3: criação manual/offline de referência pessoal de lugar.
    private var manualPlaceForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Adicionar lugar manualmente")
                    .font(.headline)
                Text("Funciona mesmo sem internet. O Buvard guarda apenas o que você escrever aqui.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nome no mural")
                        .font(.caption.weight(.medium))
                    TextField("Ex.: Hotel em Quioto, Museu, Almoço dia 2…", text: $model.customTitle)
                        .textFieldStyle(.bordered)
                        .textInputBorderShape(.roundedRectangle)
                        .accessibilityLabel("Nome no mural")
                        .accessibilityIdentifier("place-custom-title")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Endereço ou referência a guardar")
                        .font(.caption.weight(.medium))
                    TextField("Endereço, cidade ou coordenadas", text: $model.manualReference)
                        .textFieldStyle(.bordered)
                        .textInputBorderShape(.roundedRectangle)
                        .accessibilityLabel("Endereço ou referência a guardar")
                        .accessibilityIdentifier("place-manual-reference")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nota pessoal")
                        .font(.caption.weight(.medium))
                    TextField("Opcional (horário, reserva, dica…)", text: $model.personalNote)
                        .textFieldStyle(.bordered)
                        .textInputBorderShape(.roundedRectangle)
                        .accessibilityLabel("Nota pessoal")
                        .accessibilityIdentifier("place-personal-note")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: Ações

    private func add() {
        guard let draft = model.draft else { return }
        create(draft, live: model.liveResolution)
    }

    private func create(_ draft: AppLinkDraft, live: MapResolution? = nil) {
        // Return no campo e o botão padrão disparam as duas ações: só a primeira vale.
        guard !isAdding else { return }
        isAdding = true
        if let message = session.addAppLink(draft: draft, into: request.folderID, at: request.anchor) {
            isAdding = false
            errorMessage = message
            AccessibilityNotification.Announcement(message).post()
        } else {
            // Só depois de o cartão existir: uma criação recusada não deixa o lugar guardado.
            if let live {
                MapPlaceResolutionCache.shared.store(
                    ResolvedMapPlace(place: live.place, placeID: live.placeID, mapItem: live.mapItem, resolvedAt: .now),
                    forKey: draft.snapshot.dedupeKey)
            }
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
