import AppKit
import MapKit
import MuralKit
import SwiftUI

/// Página de um cartão de app: cabeçalho grande com o nome do app, o título e os botões "Abrir no <App>", "Copiar Link" e, no
/// Atalhos de um mural próprio, "Rodar".
struct AppLinkDetailView: View {
    let item: BoardItem
    let model: BoardModel
    var center: WeatherCenter = .shared

    @Environment(\.isOwnBoard) private var isOwnBoard
    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @Environment(\.systemProviders) private var providers

    var body: some View {
        if let snapshot = item.appLink {
            let app = AppleApp(snapshot.app)
            VStack(spacing: 14) {
                AppLinkHeader(app: app)
                    .accessibilityHidden(true)
                if let place = snapshot.place, place.hasValidCoordinates, !remoteContentAllowed {
                    // O `Map` busca os blocos do mapa na rede: sem permissão (mural importado), só o pino. O endereço aparece abaixo.
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                } else if let place = snapshot.place, place.hasValidCoordinates {
                    // Na página o mapa é ao vivo: aqui não há o filtro de esmaecer do mural.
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
                Text(item.title)
                    .font(.title2.weight(.semibold))
                    .lineLimit(3)
                if let author = snapshot.book?.author {
                    Text(author).foregroundStyle(.secondary).lineLimit(2)
                }
                if let subtitle = snapshot.subtitle {
                    Text(subtitle).foregroundStyle(.secondary).lineLimit(3)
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
                    HStack { buttons(for: snapshot) }
                    VStack { buttons(for: snapshot) }
                }
            }
            .multilineTextAlignment(.center)
            .centeredDetailPage()
        } else {
            Text(item.title)
        }
    }

    private func report(_ outcome: AppLinkOpener.Outcome) {
        if case .failed(let message) = outcome { model.lastError = message }
    }

    /// Os botões numa linha e, se não couberem na largura (janela estreita, idioma de palavras longas), um embaixo do outro.
    @ViewBuilder
    private func buttons(for snapshot: AppLinkSnapshot) -> some View {
        Button(AppLinkOpener.openingTitle(for: snapshot)) { report(AppLinkOpener.open(snapshot, ownBoard: isOwnBoard)) }
            .accessibilityIdentifier("app-link-open-in-app")
        if AppLinkOpener.canRun(snapshot, ownBoard: isOwnBoard) {
            Button("Rodar") { report(AppLinkOpener.run(snapshot, ownBoard: isOwnBoard)) }
                .accessibilityIdentifier("shortcut-run-detail")
        }
        if let address = snapshot.place?.address ?? snapshot.subtitle, snapshot.app == .maps {
            Button("Copiar Endereço") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(address, forType: .string)
            }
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
