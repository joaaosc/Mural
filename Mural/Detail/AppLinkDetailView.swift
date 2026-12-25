import AppKit
import MapKit
import MuralKit
import SwiftUI

/// Página de um cartão de app: cabeçalho grande com o nome do app, o título e os botões "Abrir no <App>", "Copiar Link" e, no
/// Atalhos de um mural próprio, "Rodar".
struct AppLinkDetailView: View {
    let item: BoardItem
    let model: BoardModel
    var session: BoardWindowSession?
    var center: WeatherCenter = .shared
    var resolutions: MapPlaceResolutionCache = .shared

    @Environment(\.isOwnBoard) private var isOwnBoard
    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @Environment(\.systemProviders) private var providers
    @State private var showsPlaceDetail = false
    /// `nil` até a nota guardada ser lida: sair da página antes disso não pode gravar um texto vazio por cima dela.
    @State private var noteDraft: String?
    @FocusState private var isNoteFocused: Bool

    var body: some View {
        if let snapshot = item.appLink {
            let app = AppleApp(snapshot.app)
            let isMaps = snapshot.app == .maps
            // Lido direto da caixa: o que ela descarta (prazo, revogação, memória) some daqui na hora.
            let entryBox = resolutions.box(for: snapshot.dedupeKey)
            let activeMapPlace: ResolvedMapPlace? = (isMaps && remoteContentAllowed) ? entryBox.resolved : nil

            VStack(spacing: 14) {
                AppLinkHeader(app: app)
                    .accessibilityHidden(true)
                if isMaps {
                    mapSection(resolved: activeMapPlace)
                } else if let place = snapshot.place, place.hasValidCoordinates, !remoteContentAllowed {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                } else if let place = snapshot.place, place.hasValidCoordinates {
                    let coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
                    Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 800, longitudinalMeters: 800))) {
                        Marker(place.name ?? item.title, coordinate: coordinate)
                    }
                    .mapControls { MapZoomStepper() }
                    .frame(maxWidth: 560, minHeight: 200, idealHeight: 300, maxHeight: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                if snapshot.app == .books {
                    LoadedBookCover(
                        title: item.title, author: snapshot.book?.author,
                        origin: .store(snapshot.book?.artworkURL(side: BookCoverLoader.coverSide)), width: 200)
                }
                Text(displayedTitle(activeMapPlace: activeMapPlace))
                    .font(.title2.weight(.semibold))
                    .lineLimit(3)
                if let author = snapshot.book?.author {
                    Text(author).foregroundStyle(.secondary).lineLimit(2)
                }
                if !isMaps, let subtitle = snapshot.subtitle {
                    Text(subtitle).foregroundStyle(.secondary).lineLimit(3)
                } else if let address = activeMapPlace?.place.address, !address.isEmpty {
                    Text(address).foregroundStyle(.secondary).lineLimit(3)
                }
                if isMaps {
                    personalNoteField
                }
                if snapshot.app == .weather, let place = snapshot.place { WeatherDetailAttribution(place: place, center: center) }
                if snapshot.app == .calendar, let event = snapshot.event, !event.identifier.isEmpty {
                    // O cartão só mostra o último estado: o caminho para religar o acesso está aqui, como na página do lembrete.
                    SystemAccessPrompt(
                        app: AppleAppCatalog.shared.displayName(for: .calendar), access: providers.calendar.access, pane: .calendars,
                        deniedMessage: SystemAccessPrompt.calendarsDeniedMessage,
                        request: { _ = await providers.calendar.requestAccess() })
                }
                ViewThatFits(in: .horizontal) {
                    HStack { buttons(for: snapshot, activeMapPlace: activeMapPlace) }
                    VStack { buttons(for: snapshot, activeMapPlace: activeMapPlace) }
                }
                // Uma vez só, por fora: o `ViewThatFits` monta as duas versões dos botões.
                .mapItemDetailPopover(isPresented: $showsPlaceDetail, item: activeMapPlace?.mapItem, displaysMap: false)
            }
            .multilineTextAlignment(.center)
            .centeredDetailPage()
            .task(id: item.id) {
                noteDraft = session?.captionDraft(for: item.id) ?? item.caption ?? ""
            }
            .onChange(of: item.caption) { _, newValue in
                guard !isNoteFocused else { return }
                let incoming = newValue ?? ""
                if noteDraft != incoming { noteDraft = incoming }
            }
            .onChange(of: isNoteFocused) { _, focused in
                if !focused { savePersonalNote() }
            }
            .onDisappear {
                guard isMaps, !model.isReadOnly, let noteDraft else { return }
                session?.setCaptionDraft(noteDraft, for: item.id)
                session?.commitCaptionDrafts()
                savePersonalNote()
            }
            .onChange(of: remoteContentAllowed) { _, allowed in
                if !allowed { showsPlaceDetail = false }
            }
            .task(
                id: MapLoadKey(key: snapshot.dedupeKey, isAllowed: isMaps && remoteContentAllowed, discards: entryBox.discards)
            ) {
                guard isMaps, remoteContentAllowed, snapshot.hasMapLocationReference else { return }
                _ = await resolutions.resolve(for: snapshot, remoteContentAllowed: true)
            }
        } else {
            Text(item.title)
        }
    }

    private struct MapLoadKey: Equatable {
        let key: String
        let isAllowed: Bool
        let discards: Int
    }

    @ViewBuilder
    private func mapSection(resolved: ResolvedMapPlace?) -> some View {
        if let resolved {
            Map(
                initialPosition: .region(
                    MKCoordinateRegion(center: resolved.coordinate, latitudinalMeters: 800, longitudinalMeters: 800))
            ) {
                if let mapItem = resolved.mapItem {
                    Marker(item: mapItem)
                        .mapItemDetailSelectionAccessory(.automatic)
                } else {
                    Marker(resolved.place.name ?? "", coordinate: resolved.coordinate)
                }
            }
            .mapControls { MapZoomStepper() }
            .frame(maxWidth: 560, minHeight: 200, idealHeight: 300, maxHeight: 300)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    private func displayedTitle(activeMapPlace: ResolvedMapPlace?) -> String {
        guard item.hasUnauthoredMapTitle else { return item.title }
        if let liveName = activeMapPlace?.place.name, !liveName.isEmpty { return liveName }
        return CardAccessibilityValue.unnamedMapPlace
    }

    @ViewBuilder
    private var personalNoteField: some View {
        if !model.isReadOnly {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nota pessoal")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                TextField("Adicionar nota pessoal…", text: Binding(get: { noteDraft ?? "" }, set: { noteDraft = $0 }))
                    .textFieldStyle(.bordered)
                    .textInputBorderShape(.roundedRectangle)
                    .multilineTextAlignment(.leading)
                    .focused($isNoteFocused)
                    .onSubmit { savePersonalNote() }
                    .onChange(of: noteDraft) { _, newValue in
                        if let newValue { session?.setCaptionDraft(newValue, for: item.id) }
                    }
                    .task(id: noteDraft) {
                        // Grava meio segundo depois da última tecla sem aparar espaços enquanto a pessoa digita.
                        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                        guard !Task.isCancelled else { return }
                        savePersonalNote()
                    }
                    .accessibilityIdentifier("map-detail-personal-note")
            }
            .frame(maxWidth: 420)
        } else if let caption = item.caption, !caption.isEmpty {
            Text(caption)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)
        }
    }

    private func savePersonalNote() {
        guard !model.isReadOnly, let noteDraft else { return }
        let normalized = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = model.item(id: item.id)?.caption ?? ""
        guard normalized != current else { return }
        if let session {
            session.setCaption(noteDraft, for: item.id)
        } else {
            model.setCaption(noteDraft, for: item.id)
        }
    }

    private func report(_ outcome: AppLinkOpener.Outcome) {
        if case .failed(let message) = outcome { model.lastError = message }
    }

    /// Os botões numa linha e, se não couberem na largura (janela estreita, idioma de palavras longas), um embaixo do outro.
    @ViewBuilder
    private func buttons(for snapshot: AppLinkSnapshot, activeMapPlace: ResolvedMapPlace?) -> some View {
        Button(AppLinkOpener.openingTitle(for: snapshot)) { report(AppLinkOpener.open(snapshot, ownBoard: isOwnBoard)) }
            .accessibilityIdentifier("app-link-open-in-app")
        if AppLinkOpener.canRun(snapshot, ownBoard: isOwnBoard) {
            Button("Rodar") { report(AppLinkOpener.run(snapshot, ownBoard: isOwnBoard)) }
                .accessibilityIdentifier("shortcut-run-detail")
        }
        if snapshot.app == .maps, activeMapPlace?.mapItem != nil {
            Button("Detalhes do Lugar") { showsPlaceDetail = true }
                .accessibilityIdentifier("map-place-detail-popover")
        }
        Button("Copiar Link") { PasteboardExporter.copy(item, from: model) }
    }
}

/// Atribuição do Tempo separada do mapa ao vivo da página.
struct WeatherDetailAttribution: View {
    let place: PlaceInfo
    let center: WeatherCenter
    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @Environment(\.colorScheme) private var colorScheme
    @State private var mark: NSImage?
    @State private var loadedMarkURL: URL?

    var body: some View {
        if remoteContentAllowed, let attribution = center.cached(for: place)?.attribution {
            let url = colorScheme == .dark ? attribution.markDarkURL : attribution.markLightURL
            let resolvedMark = center.cachedMark(at: url) ?? (loadedMarkURL == url ? mark : nil)
            VStack(spacing: 4) {
                if let resolvedMark {
                    Image(nsImage: resolvedMark).resizable().scaledToFit().frame(height: 14).accessibilityLabel(attribution.serviceName)
                } else {
                    // A marca desta aparência ainda não chegou (ou falhou): o nome do serviço não pode faltar ao lado do link.
                    Text(attribution.serviceName).font(.footnote).foregroundStyle(.secondary)
                }
                if let legal = attribution.httpsLegalURL {
                    Link("Fontes de dados", destination: legal).font(.footnote).accessibilityIdentifier("weather-data-sources")
                }
            }
            .task(id: url) {
                guard !Task.isCancelled, remoteContentAllowed else { return }
                if let cached = center.cachedMark(at: url) {
                    mark = cached
                    loadedMarkURL = url
                    return
                }
                let image = await center.mark(at: url)
                guard !Task.isCancelled else { return }
                mark = image
                loadedMarkURL = image == nil ? nil : url
            }
        }
    }
}
