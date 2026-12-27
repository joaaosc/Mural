import AppKit
import MuralKit
import SwiftUI

/// Cartão de lugar do Mapas (`240 × 240` no mural; menor na prévia de pasta e nas colunas estreitas, com o mapa inteiro à vista).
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
    /// Etiquetas e legenda no pé do cartão, abaixo do nome e da marca: por cima da face, elas cobririam os dois.
    var tags: [String] = []
    var caption: String?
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

    private var isUserAuthoredTitle: Bool { snapshot.hasAuthoredMapTitle(title, titleSetByUser: titleSetByUser) }

    private var authoredDisplayTitle: String { isUserAuthoredTitle ? title : CardAccessibilityValue.unnamedMapPlace }

    private var hasFooter: Bool { !tags.isEmpty || caption?.isEmpty == false }

    var body: some View {
        let entryBox = resolutions.box(for: snapshot.dedupeKey)
        let livePlace: PlaceInfo? = (remoteContentAllowed && !isStaticExport) ? (entryBox.resolved?.place ?? snapshot.place) : nil
        let showsLiveMapData = remoteContentAllowed && !isStaticExport && image != nil

        let displayed = displayedTitle(livePlace: livePlace, showsLiveMapData: showsLiveMapData)
        let address = showsLiveMapData ? visibleAddress(of: livePlace) : nil

        content(displayed: displayed, address: address, showsLiveMapData: showsLiveMapData, failed: entryBox.failed)
            .task(
                id: ResolveTrigger(
                    key: snapshot.dedupeKey, isAllowed: remoteContentAllowed && !isStaticExport,
                    retry: MapResolveRetry.shared.tick(for: itemID), discards: entryBox.discards)
            ) {
                guard remoteContentAllowed, !isStaticExport, snapshot.hasMapLocationReference else { return }
                _ = await resolutions.resolve(for: snapshot, remoteContentAllowed: true)
            }
            .task(
                id: ImageTrigger(
                    key: snapshotKey(for: livePlace), isAllowed: remoteContentAllowed && !isStaticExport,
                    retry: MapResolveRetry.shared.tick(for: itemID), discards: entryBox.discards)
            ) {
                await keepImageFresh(for: livePlace)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.spokenLabel(title: displayed, address: address))
            .preference(key: CardLiveMapLabelKey.self, value: showsLiveMapData ? Self.spokenLabel(title: displayed, address: address) : nil)
    }

    /// O que a voz diz é o que está escrito embaixo do mapa: o nome e, quando desenhado, o endereço.
    static func spokenLabel(title: String, address: String?) -> String {
        [title, address].compactMap { $0 }.joined(separator: ", ")
    }

    @ViewBuilder
    private func content(displayed: String, address: String?, showsLiveMapData: Bool, failed: Bool) -> some View {
        if snapshot.hasMapLocationReference {
            VStack(alignment: .leading, spacing: 0) {
                mapArea(showsMap: showsLiveMapData)
                    // O texto cede antes do mapa: a marca da Apple fica no canto da imagem.
                    .layoutPriority(1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayed)
                        .font(CardType.title)
                        .lineLimit(hasFooter ? 1 : 2)
                    if let address {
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
                footer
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
                footer
            }
            .paperSheet()
        }
    }

    private func displayedTitle(livePlace: PlaceInfo?, showsLiveMapData: Bool) -> String {
        if !isUserAuthoredTitle, showsLiveMapData, let liveName = livePlace?.name, !liveName.isEmpty { return liveName }
        return authoredDisplayTitle
    }

    /// O endereço cede o lugar às etiquetas e à legenda.
    private func visibleAddress(of place: PlaceInfo?) -> String? {
        guard !hasFooter, snapshot.hasMapLocationReference, let address = place?.address, !address.isEmpty else { return nil }
        return address
    }

    @ViewBuilder
    private var footer: some View {
        CardTagsRow(tags: tags)
        CardCaptionView(caption: caption)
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

    /// Imagem do mapa inteira (`240 × 140`), ou o selo cartográfico vetorial. Num cartão mais estreito ela encolhe junto, sem corte: a
    /// marca da Apple e o "Legal" ficam nos cantos de baixo.
    private func mapArea(showsMap: Bool) -> some View {
        ZStack {
            if showsMap, let image {
                Image(nsImage: image).resizable()
            } else {
                MapEditorialStamp()
            }
        }
        .aspectRatio(Self.mapWidth / Self.mapHeight, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    // MARK: Tarefas

    private struct ImageTrigger: Equatable {
        var key: MapSnapshotCache.Key?
        var isAllowed: Bool
        var retry: Int
        var discards: Int
    }

    private struct ResolveTrigger: Equatable {
        var key: String
        var isAllowed: Bool
        var retry: Int
        var discards: Int
    }

    private func snapshotKey(for place: PlaceInfo?) -> MapSnapshotCache.Key? {
        guard let place, place.hasValidCoordinates else { return nil }
        return MapSnapshotCache.Key(
            latitude: place.latitude, longitude: place.longitude, width: Self.mapWidth, height: Self.mapHeight,
            isDark: colorScheme == .dark, scale: displayScale)
    }

    /// Carrega o mapa e o renova quando ele vence (30 minutos): o cartão à vista não segura a imagem além do prazo.
    private func keepImageFresh(for place: PlaceInfo?) async {
        image = nil
        guard remoteContentAllowed, !isStaticExport, let key = snapshotKey(for: place) else { return }
        while !Task.isCancelled {
            let loaded = await snapshots.image(for: key)
            guard !Task.isCancelled else { return }
            image = loaded
            guard loaded != nil, let life = snapshots.timeToLive(for: key) else { return }
            do { try await Task.sleep(for: .seconds(max(1, life))) } catch { return }
        }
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
