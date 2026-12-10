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
    @State private var loadedMarkURL: URL?
    /// A busca do lugar falhou de forma passageira (sem rede); "Atualizar" tenta de novo.
    @State private var gaveUp = false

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
                AppLinkHeader(
                    app: .weather, foreground: data == nil ? .primary : .white,
                    capsule: data == nil ? nil : AppLinkHeader.onGradient)
                Text(city).font(CardType.title).lineLimit(1)
                if let data {
                    forecastBody(data)
                } else {
                    Spacer(minLength: 0)
                    Text(status.text).font(CardType.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
            .foregroundStyle(data == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .clipShape(Theme.cardShape)
        .cardShadow()
        .task(id: ResolveKey(needed: needsResolution, retry: MapResolveRetry.shared.tick)) { await resolveIfNeeded() }
        .task(id: PlaceKey(place: snapshot.place, allowed: remoteContentAllowed, refresh: center.refreshCount(for: snapshot.place))) {
            await keepForecastFresh()
        }
        // A marca segue a previsão do lugar e tenta de novo a cada previsão renovada enquanto a imagem faltar (o recuo de 60 s do
        // `WeatherCenter` evita insistência); enquanto isso o cartão mostra o nome do serviço em texto.
        .task(id: MarkKey(url: forecast?.attribution.markDarkURL, expires: forecast?.expires, allowed: remoteContentAllowed)) {
            guard remoteContentAllowed, let url = forecast?.attribution.markDarkURL else {
                mark = nil
                loadedMarkURL = nil
                return
            }
            let image = await center.mark(at: url)
            guard !Task.isCancelled else { return }
            mark = image
            loadedMarkURL = image == nil ? nil : url
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            data.map {
                String(
                    localized: "\(WeatherFormat.spoken($0, city: city)), fonte: \($0.attribution.serviceName)",
                    comment: "Fala do cartão do tempo. Os valores são a previsão falada e o nome do serviço de dados.")
            } ?? WeatherFormat.spoken(status, city: city))
    }

    private var status: WeatherStatus {
        WeatherFormat.status(
            place: snapshot.place, subtitle: snapshot.subtitle, remoteAllowed: remoteContentAllowed,
            failed: snapshot.place.map { center.failed(for: $0) } ?? gaveUp,
            regionUnavailable: snapshot.place.map { center.failureReason(for: $0) == .regionUnavailable } ?? false)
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
                Image(systemName: WeatherSymbolStyle.safeSymbolName(data.symbolName))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 28))
                    .accessibilityHidden(true)
            }
            Text(data.condition).font(CardType.caption).lineLimit(1)
            Text("Máx. \(WeatherFormat.degrees(data.high)) Mín. \(WeatherFormat.degrees(data.low))").font(CardType.caption).lineLimit(1)
            Spacer(minLength: 0)
            attribution(data.attribution)
        }
    }

    /// A marca baixada pelo `WeatherCenter` para a URL desta previsão; sem ela, o nome do serviço em texto. O link das fontes está
    /// na página e no menu do cartão.
    @ViewBuilder
    private func attribution(_ data: WeatherAttributionData) -> some View {
        if let mark, loadedMarkURL == data.markDarkURL {
            Image(nsImage: mark)
                .resizable()
                .scaledToFit()
                .frame(height: 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(data.serviceName)
        } else {
            Text(data.serviceName).font(CardType.caption.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Tarefas

    private struct PlaceKey: Hashable {
        var place: PlaceInfo?
        var allowed: Bool
        var refresh: Int
    }

    /// Muda quando a previsão troca de marca ou é renovada (`expires` novo): é o que reabre a tentativa de baixar a imagem.
    private struct MarkKey: Hashable {
        var url: URL?
        var expires: Date?
        var allowed: Bool
    }

    private struct ResolveKey: Hashable {
        var needed: Bool
        var retry: Int
    }

    /// Pede a previsão e liga a renovação do lugar no `WeatherCenter` (uma por lugar, enquanto algum cartão dele estiver na tela).
    /// A tarefa fica viva até o cartão sair da tela ou a chave mudar, e então devolve o pedido.
    private func keepForecastFresh() async {
        guard remoteContentAllowed, let place = snapshot.place, place.hasValidCoordinates else { return }
        center.watch(place)
        defer { center.unwatch(place) }
        _ = await center.forecast(for: place)
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(86_400)) } catch { return }
        }
    }

    private func resolveIfNeeded() async {
        gaveUp = false
        guard needsResolution, let model else { return }
        // Falha passageira não grava nada: uma nova aparição só tenta depois de `retryInterval`.
        guard MapLinkResolver.shouldAttempt(itemID: itemID) else {
            gaveUp = true
            return
        }
        let result = await MapLinkResolver.shared.resolve(snapshot)
        guard !Task.isCancelled else { return }
        switch result {
        case .found(let found): model.updateAppLinkPlace(itemID: itemID, place: found.place, subtitle: found.place.address)
        case .notFound: model.updateAppLinkPlace(itemID: itemID, place: nil, subtitle: MapLinkResolver.failureSubtitle)
        case .unavailable: gaveUp = true
        }
    }
}
