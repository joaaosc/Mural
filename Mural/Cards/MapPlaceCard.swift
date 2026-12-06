import AppKit
import MuralKit
import SwiftUI

/// Cartão de lugar do Mapas. Com o lugar conhecido (300 × 300, quadrado): o mapa sem detalhes ocupa toda a largura no alto, com o pino,
/// e embaixo ficam o nome, o endereço e o nome do app. Sem ele (240 × 120): "Localizando…" enquanto o `MapLinkResolver` trabalha, e o
/// aviso gravado se não deu.
///
/// A imagem vem de `MapSnapshotCache`, não de um `Map` ao vivo: o `Map` do SwiftUI é AppKit por baixo e não desenha sob o filtro de
/// esmaecer do mural, além de pesar por cartão. Sem imagem (offline, sem permissão), fica o pino de reserva. A capa do mural
/// desenha o cartão sem a imagem quando ela não está no cache (aceito).
struct MapPlaceCard: View {
    let snapshot: AppLinkSnapshot
    let title: String
    let itemID: UUID
    /// `nil` nas prévias: sem modelo não há como gravar o lugar.
    let model: BoardModel?

    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var image: NSImage?
    /// A última tentativa de localizar não deu (falha passageira) ou foi adiada: sem spinner até a próxima aparição ou "Atualizar".
    @State private var gaveUp = false

    private static let mapHeight: CGFloat = 140
    /// A largura do cartão no mural (`BoardLayout.cardSize`): o mapa vai de borda a borda. O teste confere que as duas contas não se separam.
    static let mapWidth: CGFloat = 240
    /// Recuo do texto embaixo do mapa: o mesmo do papel dos outros cartões.
    private static let textInset: CGFloat = 10

    private var app: AppleApp { .maps }

    var body: some View {
        content
            .task(id: ResolveTrigger(needed: needsResolution, retry: MapResolveRetry.shared.tick)) { await resolveIfNeeded() }
            .task(id: ImageTrigger(key: snapshotKey, isAllowed: remoteContentAllowed)) { await loadImage() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
    }

    @ViewBuilder
    private var content: some View {
        if let place = snapshot.place {
            VStack(alignment: .leading, spacing: 0) {
                mapArea
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name ?? title).font(CardType.title).lineLimit(2)
                    if let address = place.address ?? snapshot.subtitle {
                        Text(address).font(CardType.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    appFooter
                }
                .padding(Self.textInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            // O papel e a sombra do `paperSheet`, sem o recuo dele: o mapa vai de borda a borda, e o recorte arredondado do cartão
            // inteiro faz os cantos de cima do mapa acompanharem os do cartão.
            .background { ThemeFill(\.paper, in: Rectangle()) }
            .clipShape(Theme.cardShape)
            .cardShadow()
        } else {
            VStack(alignment: .leading, spacing: 6) {
                AppLinkHeader(app: app)
                Spacer(minLength: 0)
                Text(title).font(CardType.title).lineLimit(2)
                if snapshot.subtitle == MapLinkResolver.failureSubtitle {
                    // O mesmo texto de `MapLinkResolver.failureSubtitle`, que fica gravado no cartão: só a exibição é traduzida.
                    Text("Não foi possível localizar").font(CardType.caption).foregroundStyle(.secondary)
                } else if needsResolution && !gaveUp {
                    HStack(spacing: 4) {
                        LoadingIndicator()
                        Text("Localizando…").font(CardType.caption).foregroundStyle(.secondary)
                    }
                } else {
                    // Sem spinner quando nada está sendo feito: sem permissão, mural só leitura ou tentativa que não deu.
                    Text(remoteContentAllowed ? "Sem localização" : "Permita carregar conteúdo da web")
                        .font(CardType.caption).foregroundStyle(.secondary)
                }
            }
            .paperSheet()
        }
    }

    /// O símbolo e o nome do app, discretos, no pé do cartão (sem vidro: o cartão passa pelo filtro de esmaecer do mural).
    private var appFooter: some View {
        HStack(spacing: 4) {
            Image(systemName: app.symbol)
            Text(AppleAppCatalog.shared.displayName(for: app))
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    /// A imagem do mapa ou, sem ela, um retângulo com o pino. Sem recorte arredondado próprio: os cantos de cima vêm do cartão.
    private var mapArea: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: Self.mapHeight)
        .clipped()
        .accessibilityHidden(true)
    }

    // MARK: Tarefas

    /// Muda quando o lugar, a aparência, a tela ou a permissão mudam: a imagem antiga deixa de valer.
    private struct ImageTrigger: Equatable {
        var key: MapSnapshotCache.Key?
        var isAllowed: Bool
    }

    private struct ResolveTrigger: Equatable {
        var needed: Bool
        var retry: Int
    }

    private var snapshotKey: MapSnapshotCache.Key? {
        guard let place = snapshot.place, place.hasValidCoordinates else { return nil }
        return MapSnapshotCache.Key(
            latitude: place.latitude, longitude: place.longitude, width: Self.mapWidth, height: Self.mapHeight,
            isDark: colorScheme == .dark, scale: displayScale)
    }

    /// Mostra o que há no cache sempre; só vai à rede com permissão. A tarefa é cancelada quando o cartão sai ou o `id` muda,
    /// e o cache cancela o render se ninguém mais espera por ele.
    private func loadImage() async {
        image = nil
        guard let key = snapshotKey else { return }
        if let cached = MapSnapshotCache.shared.cachedImage(for: key) {
            image = cached
            return
        }
        guard remoteContentAllowed else { return }
        let loaded = await MapSnapshotCache.shared.image(for: key)
        if !Task.isCancelled { image = loaded }
    }

    /// Falta o lugar, ainda não falhou e é permitido buscar na rede (mural recebido de arquivo pede permissão antes).
    private var needsResolution: Bool {
        MapLinkResolver.needsResolution(
            snapshot, remoteAllowed: remoteContentAllowed, isReadOnly: model?.isReadOnly ?? true)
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

#if DEBUG
#Preview("Lugar do Mapas", traits: .fixedLayout(width: 340, height: 340)) {
    MapPlaceCard(
        snapshot: AppLinkSnapshot(
            app: .maps, url: URL(string: "https://maps.apple.com/place?coordinate=-23.5505,-46.6333")!, title: "Centro",
            place: PlaceInfo(latitude: -23.5505, longitude: -46.6333, name: "Praça da Sé", address: "Praça da Sé, São Paulo, SP, Brasil")),
        title: "Centro", itemID: UUID(), model: nil
    )
    .frame(width: 240, height: 240)
    .padding(20)
}
#endif
