import AppKit
import MuralKit
import SwiftUI

/// Cartão de lugar do Mapas. Com o lugar conhecido (320 × 220): imagem do mapa em cima, nome e endereço embaixo. Sem ele
/// (240 × 120): "Localizando…" enquanto o `MapLinkResolver` trabalha, e o aviso gravado se não deu.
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
    @State private var image: NSImage?

    private static let mapHeight: CGFloat = 140
    private static let mapWidth: CGFloat = 300

    private var app: AppleApp { .maps }

    var body: some View {
        content
            .task(id: needsResolution) { await resolveIfNeeded() }
            .task(id: snapshotKey) { await loadImage() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
    }

    @ViewBuilder
    private var content: some View {
        if let place = snapshot.place {
            VStack(alignment: .leading, spacing: 6) {
                mapArea
                    .overlay(alignment: .topLeading) { AppLinkHeader(app: app).padding(6) }
                Text(place.name ?? title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let address = place.address ?? snapshot.subtitle {
                    Text(address).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .paperSheet()
        } else {
            VStack(alignment: .leading, spacing: 6) {
                AppLinkHeader(app: app)
                Spacer(minLength: 0)
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                if snapshot.subtitle == MapLinkResolver.failureSubtitle {
                    Text(MapLinkResolver.failureSubtitle).font(.system(size: 9)).foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 4) {
                        LoadingIndicator()
                        Text("Localizando…").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                }
            }
            .paperSheet()
        }
    }

    /// A imagem do mapa ou, sem ela, um retângulo com o pino.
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
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }

    // MARK: Tarefas

    private var snapshotKey: MapSnapshotCache.Key? {
        guard let place = snapshot.place, place.hasValidCoordinates else { return nil }
        return MapSnapshotCache.Key(
            latitude: place.latitude, longitude: place.longitude, width: Self.mapWidth, height: Self.mapHeight,
            isDark: colorScheme == .dark)
    }

    private func loadImage() async {
        guard let key = snapshotKey, remoteContentAllowed else { return }
        if let cached = MapSnapshotCache.shared.cachedImage(for: key) {
            image = cached
            return
        }
        image = await MapSnapshotCache.shared.image(for: key)
    }

    /// Falta o lugar, ainda não falhou e é permitido buscar na rede (mural recebido de arquivo pede permissão antes).
    private var needsResolution: Bool {
        MapLinkResolver.needsResolution(
            snapshot, remoteAllowed: remoteContentAllowed, isReadOnly: model?.isReadOnly ?? true)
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

#if DEBUG
#Preview("Lugar do Mapas", traits: .fixedLayout(width: 400, height: 280)) {
    MapPlaceCard(
        snapshot: AppLinkSnapshot(
            app: .maps, url: URL(string: "https://maps.apple.com/place?coordinate=-23.5505,-46.6333")!, title: "Centro",
            place: PlaceInfo(latitude: -23.5505, longitude: -46.6333, name: "Centro", address: "São Paulo, SP")),
        title: "Centro", itemID: UUID(), model: nil
    )
    .frame(width: 320, height: 220)
    .padding(20)
}
#endif
