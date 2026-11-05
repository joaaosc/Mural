import AppKit
import MuralKit
import SwiftUI

/// Cartão da previsão do tempo (240 × 160). Com a previsão: degradê por tipo de tempo, cidade, temperatura, símbolo, condição, máxima
/// e mínima, e a marca Apple Weather no rodapé (exigida pela Apple). Sem ela (sem permissão do WeatherKit, sem rede, sem lugar):
/// fundo neutro, a cidade e "Previsão indisponível".
///
/// A previsão não é gravada no mural: vem de `WeatherCenter`, que a guarda em memória até `expires`. Só pede a previsão quem está
/// na tela (a vista do cartão só existe então) e com conteúdo remoto liberado.
struct WeatherCard: View {
    let snapshot: AppLinkSnapshot
    let title: String
    let itemID: UUID
    /// `nil` nas prévias: sem modelo não há como gravar o lugar.
    let model: BoardModel?
    var center: WeatherCenter = .shared

    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @State private var mark: NSImage?

    private var city: String { snapshot.place?.name ?? title }
    private var forecast: WeatherCardData? { snapshot.place.flatMap { center.cached(for: $0) } }

    private var needsResolution: Bool {
        MapLinkResolver.needsResolution(snapshot, remoteAllowed: remoteContentAllowed, isReadOnly: model?.isReadOnly ?? true)
    }

    var body: some View {
        let data = forecast
        ZStack(alignment: .topLeading) {
            background(data)
            VStack(alignment: .leading, spacing: 4) {
                AppLinkHeader(app: .weather, foreground: data == nil ? .primary : .white)
                Text(city).font(.headline).lineLimit(1)
                if let data {
                    forecastBody(data)
                } else {
                    Spacer(minLength: 0)
                    Text(statusText).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
            .foregroundStyle(data == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous))
        .cardShadow()
        .task(id: needsResolution) { await resolveIfNeeded() }
        .task(id: PlaceKey(place: snapshot.place, allowed: remoteContentAllowed)) { await keepForecastFresh() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(data.map { WeatherFormat.spoken($0, city: city) } ?? WeatherFormat.unavailable(city: city))
    }

    private var statusText: String {
        needsResolution || (snapshot.place == nil && snapshot.subtitle != MapLinkResolver.failureSubtitle)
            ? "Localizando…" : "Previsão indisponível"
    }

    @ViewBuilder
    private func background(_ data: WeatherCardData?) -> some View {
        if let data {
            WeatherSymbolStyle.gradient(data.kind, isDaylight: data.isDaylight)
        } else {
            Rectangle().fill(.quaternary)
        }
    }

    private func forecastBody(_ data: WeatherCardData) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center) {
                Text(WeatherFormat.degrees(data.temperature)).font(.system(size: 34, weight: .light))
                Spacer(minLength: 0)
                Image(systemName: data.symbolName)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 28))
                    .accessibilityHidden(true)
            }
            Text(data.condition).font(.caption).lineLimit(1)
            Text("Máx. \(WeatherFormat.degrees(data.high)) Mín. \(WeatherFormat.degrees(data.low))").font(.caption2).lineLimit(1)
            Spacer(minLength: 0)
            attribution(data.attribution)
        }
    }

    /// A marca é baixada uma vez no `WeatherCenter`; sem ela, o nome do serviço em texto.
    @ViewBuilder
    private func attribution(_ data: WeatherAttributionData) -> some View {
        if let mark {
            Image(nsImage: mark).resizable().scaledToFit().frame(height: 10).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(data.serviceName).font(.system(size: 9, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Tarefas

    private struct PlaceKey: Hashable {
        var place: PlaceInfo?
        var allowed: Bool
    }

    private func keepForecastFresh() async {
        guard remoteContentAllowed, let place = snapshot.place, place.hasValidCoordinates else { return }
        while !Task.isCancelled {
            guard let data = await center.forecast(for: place) else { return }
            mark = await center.mark(at: data.attribution.markDarkURL)
            // Dorme até a previsão vencer e pede de novo (no mínimo 1 min, para não girar em falso).
            try? await Task.sleep(for: .seconds(max(60, data.expires.timeIntervalSinceNow)))
        }
    }

    private func resolveIfNeeded() async {
        guard needsResolution, let model else { return }
        let found = await MapLinkResolver().resolve(snapshot)
        guard !Task.isCancelled else { return }
        if let found {
            model.updateAppLinkPlace(itemID: itemID, place: found.place, subtitle: found.place.address)
        } else {
            model.updateAppLinkPlace(itemID: itemID, place: nil, subtitle: MapLinkResolver.failureSubtitle)
        }
    }
}
