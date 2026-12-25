import AppKit
import MuralKit
import SwiftUI

/// Cartão de lugar do Mapas (geometria fixa `240 × 240` para lugares com referência).
///
/// - Resolução e snapshot vivem exclusivamente em RAM (`MapPlaceResolutionCache` + `MapSnapshotCache`), sem gravar dados do MapKit em disco.
/// - Trava rígida do Anexo 6 §2.4: nome/endereço vindos do MapKit só são exibidos quando o mapa Apple está visível na tela
///   (`remoteContentAllowed && !isStaticExport && image != nil`).
/// - Sem mapa (offline, bloqueado, carregando, capa de mural ou PNG): exibe selo cartográfico vetorial próprio e apenas autoria da pessoa.
struct MapPlaceCard: View {
    let snapshot: AppLinkSnapshot
    let title: String
    let itemID: UUID
    var titleSetByUser: Bool = false
    /// Mantido na assinatura para compatibilidade; o cartão nunca grava dados do MapKit de volta em `model`.
    let model: BoardModel?
    var snapshots: MapSnapshotCache = .shared
    var resolutions: MapPlaceResolutionCache = .shared

    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @Environment(\.isStaticExport) private var isStaticExport
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var image: NSImage?

    private static let mapHeight: CGFloat = 140
    /// A largura do cartão no mural (`BoardLayout.cardSize`): o mapa vai de borda a borda. O teste confere que as duas contas não se separam.
    static let mapWidth: CGFloat = 240
    /// Recuo do texto embaixo do mapa: o mesmo do papel dos outros cartões.
    private static let textInset: CGFloat = 10

    private var app: AppleApp { .maps }

    private var isUserAuthoredTitle: Bool {
        titleSetByUser || snapshot.map?.origin == .userProvided
    }

    private var authoredDisplayTitle: String {
        if isUserAuthoredTitle, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return title
        }
        return String(localized: "Lugar no Mapas", comment: "Título genérico de um lugar do Mapas sem nome dado pela pessoa")
    }

    var body: some View {
        let entryBox = resolutions.box(for: snapshot.dedupeKey)
        let livePlace: PlaceInfo? = (remoteContentAllowed && !isStaticExport) ? (entryBox.resolved?.place ?? snapshot.place) : nil
        let showsLiveMapData = remoteContentAllowed && !isStaticExport && image != nil

        content(livePlace: livePlace, showsLiveMapData: showsLiveMapData, failed: entryBox.failed)
            .task(
                id: ResolveTrigger(
                    key: snapshot.dedupeKey, isAllowed: remoteContentAllowed && !isStaticExport,
                    retry: MapResolveRetry.shared.tick)
            ) {
                guard remoteContentAllowed, !isStaticExport, snapshot.hasMapLocationReference else { return }
                _ = await resolutions.resolve(for: snapshot, remoteContentAllowed: true)
            }
            .task(id: ImageTrigger(key: snapshotKey(for: livePlace), isAllowed: remoteContentAllowed && !isStaticExport)) {
                await loadImage(for: livePlace)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(authoredDisplayTitle)
    }

    @ViewBuilder
    private func content(livePlace: PlaceInfo?, showsLiveMapData: Bool, failed: Bool) -> some View {
        if snapshot.hasMapLocationReference {
            VStack(alignment: .leading, spacing: 0) {
                mapArea(showsMap: showsLiveMapData)
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayedTitle(livePlace: livePlace, showsLiveMapData: showsLiveMapData))
                        .font(CardType.title)
                        .lineLimit(2)
                    if showsLiveMapData, let address = livePlace?.address, !address.isEmpty {
                        Text(address)
                            .font(CardType.caption)
                            .foregroundStyle(Theme.cardMetadata)
                            .lineLimit(2)
                    } else if !isStaticExport, !showsLiveMapData {
                        if !remoteContentAllowed {
                            Text("Permita carregar conteúdo da web")
                                .font(CardType.caption)
                                .foregroundStyle(Theme.cardMetadata)
                                .lineLimit(1)
                        } else if failed {
                            Text("Não foi possível localizar")
                                .font(CardType.caption)
                                .foregroundStyle(Theme.cardMetadata)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    appFooter(showsAppleMapsAttribution: showsLiveMapData)
                }
                .padding(.horizontal, Self.textInset)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .background { ThemeFill(\.paper, in: Rectangle()) }
            .clipShape(Theme.cardShape)
            .cardShadow()
        } else {
            VStack(alignment: .leading, spacing: 6) {
                AppLinkHeader(app: app)
                Spacer(minLength: 0)
                Text(authoredDisplayTitle).font(CardType.title).lineLimit(2)
                if !isStaticExport {
                    Text(remoteContentAllowed ? "Sem localização" : "Permita carregar conteúdo da web")
                        .font(CardType.caption)
                        .foregroundStyle(Theme.cardMetadata)
                }
            }
            .paperSheet()
        }
    }

    private func displayedTitle(livePlace: PlaceInfo?, showsLiveMapData: Bool) -> String {
        if isUserAuthoredTitle, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return title
        }
        if showsLiveMapData, let liveName = livePlace?.name, !liveName.isEmpty {
            return liveName
        }
        return String(localized: "Lugar no Mapas", comment: "Título genérico de um lugar do Mapas sem nome dado pela pessoa")
    }

    /// O símbolo e o nome do app, discretos, no pé do cartão (abaixo da área do mapa, sem cobrir os cantos do snapshot).
    private func appFooter(showsAppleMapsAttribution: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: app.symbol)
            Text(showsAppleMapsAttribution ? "Apple Maps" : AppleAppCatalog.shared.displayName(for: app))
        }
        .font(.caption2)
        .foregroundStyle(Theme.cardMetadata)
        .accessibilityHidden(true)
    }

    /// Snapshot exato `240 × 140` em `.scaledToFit()` (sem crop nem overlays sobre os cantos de baixo) ou selo cartográfico vetorial.
    private func mapArea(showsMap: Bool) -> some View {
        ZStack {
            if showsMap, let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Self.mapWidth, height: Self.mapHeight)
            } else {
                MapEditorialStamp()
            }
        }
        .frame(width: Self.mapWidth, height: Self.mapHeight)
        .accessibilityHidden(true)
    }

    // MARK: Tarefas

    private struct ImageTrigger: Equatable {
        var key: MapSnapshotCache.Key?
        var isAllowed: Bool
    }

    private struct ResolveTrigger: Equatable {
        var key: String
        var isAllowed: Bool
        var retry: Int
    }

    private func snapshotKey(for place: PlaceInfo?) -> MapSnapshotCache.Key? {
        guard let place, place.hasValidCoordinates else { return nil }
        return MapSnapshotCache.Key(
            latitude: place.latitude, longitude: place.longitude, width: Self.mapWidth, height: Self.mapHeight,
            isDark: colorScheme == .dark, scale: displayScale)
    }

    private func loadImage(for place: PlaceInfo?) async {
        image = nil
        guard !Task.isCancelled, remoteContentAllowed, !isStaticExport, let key = snapshotKey(for: place) else { return }
        let loaded = await snapshots.image(for: key)
        if !Task.isCancelled { image = loaded }
    }
}

/// Selo cartográfico editorial em vetor SwiftUI puro usado quando não há mapa Apple carregado (offline, bloqueado, capa e PNG).
private struct MapEditorialStamp: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary.opacity(0.6))
            Canvas { context, size in
                let step: CGFloat = 24
                var path = Path()
                for x in stride(from: step, to: size.width, by: step) {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                }
                for y in stride(from: step, to: size.height, by: step) {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(path, with: .color(.secondary.opacity(0.14)), lineWidth: 0.5)
            }
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(Theme.cardMetadata)
        }
    }
}

#if DEBUG
#Preview("Lugar do Mapas", traits: .fixedLayout(width: 340, height: 340)) {
    MapPlaceCard(
        snapshot: AppLinkSnapshot(
            app: .maps, url: URL(string: "https://maps.apple.com/place?place-id=I123")!, title: "Almoço dia 2",
            map: AppLinkMap(origin: .applePlaceID, placeID: "I123")),
        title: "Almoço dia 2", itemID: UUID(), titleSetByUser: true, model: nil
    )
    .frame(width: 240, height: 240)
    .padding(20)
}
#endif
