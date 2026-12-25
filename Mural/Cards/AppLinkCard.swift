import AppKit
import MuralKit
import SwiftUI

/// Cartão de um app da Apple (Notas, Atalhos, Mapas, Calendário, Tempo): cabeçalho comum com o ícone e o nome do app, e o corpo
/// de cada um. O elemento de acessibilidade e o clique são do `CardButton`, por fora; o cabeçalho é uma cápsula sólida, sem vidro.
struct AppLinkCard: View {
    let snapshot: AppLinkSnapshot
    let title: String
    var itemID = UUID()
    var titleSetByUser = false
    var model: BoardModel?
    /// Só o Atalhos e o Mapas desenham o próprio rodapé (ver `CardButton`).
    var footerTags: [String] = []
    var footerCaption: String?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.systemProviders) private var providers
    @Environment(WeatherCenter.self) private var weather: WeatherCenter?

    var body: some View {
        switch snapshot.app {
        case .notes: notes
        case .shortcuts: shortcuts
        case .maps:
            MapPlaceCard(
                snapshot: snapshot, title: title, itemID: itemID, titleSetByUser: titleSetByUser, model: model, tags: footerTags,
                caption: footerCaption)
        case .weather: WeatherCard(snapshot: snapshot, title: title, itemID: itemID, model: model, center: weather ?? .shared)
        case .calendar:
            if let event = snapshot.event {
                CalendarEventCard(event: event, title: title, accessNotice: SystemAccessNotice.calendar(providers.calendar))
            } else {
                generic
            }
        case .books:
            BookCard(
                title: title, author: snapshot.book?.author, origin: .store(snapshot.book?.artworkURL(side: BookCoverLoader.coverSide)))
        }
    }

    private var appleApp: AppleApp { AppleApp(snapshot.app) }

    /// O Notas: papel amarelado claro (no escuro o amarelo some). O cartão não mostra o texto da nota: o Notas não oferece API
    /// para lê-lo, só o link.
    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppLinkHeader(app: appleApp)
            Spacer(minLength: 0)
            Text(title)
                .font(CardType.title)
                .lineLimit(2)
            Text(
                snapshot.subtitle
                    ?? String(
                        localized: "Abrir no \(AppleAppCatalog.shared.displayName(for: appleApp))",
                        comment: "Legenda do cartão de um app da Apple. O valor é o nome do app, como Notas.")
            )
            .font(CardType.caption)
            .foregroundStyle(Theme.cardMetadata)
            .lineLimit(1)
        }
        .paperSheet(tint: colorScheme == .dark ? nil : Color(nsColor: .systemYellow))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    static let runButtonSide: CGFloat = 26

    static func runButtonScale(zoom: CGFloat) -> CGFloat {
        max(1, 20 / (runButtonSide * zoom))
    }

    /// A reserva acompanha o botão Rodar, inclusive quando o zoom diminui.
    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: appleApp.symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .frame(height: 20)
                    .accessibilityHidden(true)
                Text(title)
                    .font(CardType.title)
                    .lineLimit(3)
            }
            .foregroundStyle(.white)
            .padding([.horizontal, .top], 10)
            Spacer(minLength: 0)
            ShortcutsCardFooter(tags: footerTags, caption: footerCaption)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Theme.cardShape.fill(
                LinearGradient(
                    colors: [appleApp.tint.mix(with: .black, by: 0.25), appleApp.tint.mix(with: .black, by: 0.55)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .cardShadow()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(AppleAppCatalog.shared.displayName(for: appleApp))
    }

    /// O Calendário sem evento (link colado de fora): nome e subtítulo.
    private var generic: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppLinkHeader(app: appleApp)
            Spacer(minLength: 0)
            Text(title)
                .font(CardType.title)
                .lineLimit(2)
            if let subtitle = snapshot.subtitle {
                Text(subtitle).font(CardType.caption).foregroundStyle(Theme.cardMetadata).lineLimit(2)
            }
        }
        .paperSheet()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

/// Etiquetas e legenda do Atalhos com a reserva do botão Rodar. O zoom é lido aqui, numa view-folha: na raiz do `AppLinkCard`,
/// todo cartão de app seria refeito a cada zoom, e só este usa o valor.
private struct ShortcutsCardFooter: View {
    let tags: [String]
    let caption: String?

    @Environment(\.canvasZoom) private var canvasZoom

    var body: some View {
        let inset = AppLinkCard.runButtonSide * AppLinkCard.runButtonScale(zoom: canvasZoom) + 8
        VStack(spacing: 0) {
            CardTagsRow(visibleCount: inset > 44 ? 0 : 1, tags: tags)
            CardCaptionView(caption: caption)
        }
        .padding(.trailing, inset)
        .frame(minHeight: inset, alignment: .bottom)
    }
}

/// Símbolo do app e nome localizado numa cápsula tingida com a cor do app. A cápsula é sólida, e não de vidro: o cartão passa pelo filtro
/// de esmaecer do mural (`CardEmphasisEffect`), e o vidro dentro dele perde o fundo e o texto, ficando uma pílula escura vazia.
struct AppLinkHeader: View {
    let app: AppleApp
    var foreground: Color = .primary
    /// Cor da cápsula; sem ela, a cor do app a 18 %. Sobre o degradê da própria cor do app (Tempo com previsão, texto
    /// branco) a cápsula tingida some: ali vale `onGradient`.
    var capsule: Color?

    /// Branco translúcido, que se destaca de um degradê colorido onde a cápsula tingida se confundiria com o fundo.
    static let onGradient = Color.white.opacity(0.22)

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: app.symbol)
                .font(CardType.caption.weight(.medium))
                .foregroundStyle(foreground)
                .accessibilityHidden(true)
            Text(AppleAppCatalog.shared.displayName(for: app))
                .font(CardType.caption.weight(.medium))
                .foregroundStyle(foreground)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(capsule ?? app.tint.opacity(0.18), in: .capsule)
    }
}

#if DEBUG
#Preview("Notas e Atalhos", traits: .fixedLayout(width: 560, height: 180)) {
    HStack(spacing: 20) {
        AppLinkCard(
            snapshot: AppLinkSnapshot(app: .notes, url: URL(string: "applenotes://showNote?identifier=A")!, title: "Lista de compras"),
            title: "Lista de compras"
        )
        .frame(width: 240, height: 120)
        AppLinkCard(
            snapshot: AppLinkSnapshot(app: .shortcuts, url: URL(string: "shortcuts://run-shortcut?name=Resumo")!, title: "Resumo do dia"),
            title: "Resumo do dia"
        )
        .frame(width: 120, height: 120)
    }
    .padding(20)
}

/// O cabeçalho branco do Tempo sobre o degradê, como no cartão com previsão: o `WeatherCard` só o desenha assim com a previsão no
/// cache, que uma prévia estática não espera.
private struct WeatherBadgeOnGradient: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            WeatherSymbolStyle.gradient(.clear, isDaylight: true)
            VStack(alignment: .leading, spacing: 4) {
                AppLinkHeader(app: .weather, foreground: .white, capsule: AppLinkHeader.onGradient)
                Text("São Paulo").font(CardType.title)
                Text("Parcialmente nublado").font(CardType.caption)
            }
            .foregroundStyle(.white)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .clipShape(Theme.cardShape)
        .cardShadow()
    }
}

/// Os cartões de app que levam o selo do app sobre o fundo (Calendário, Mapas com lugar, Tempo sem e com previsão), com o
/// destaque dado: 1 é o cartão normal; abaixo de 1 é como ele fica ao passar o ponteiro sobre uma pasta, pelo filtro de cor do mural.
private struct AppLinkBadgesRow: View {
    var emphasis: Double

    private let place = PlaceInfo(latitude: -23.5505, longitude: -46.6333, name: "São Paulo", address: "São Paulo, SP")

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            card(width: 240, height: 120) {
                CalendarEventCard(
                    event: EventInfo(
                        identifier: "x", start: .now.addingTimeInterval(86_400), end: .now.addingTimeInterval(90_000), location: "Sala 3",
                        calendarTitle: "Trabalho", calendarColorHex: "#007AFF"),
                    title: "Reunião de planejamento")
            }
            card(width: 300, height: 300) {
                MapPlaceCard(
                    snapshot: AppLinkSnapshot(
                        app: .maps, url: URL(string: "https://maps.apple.com/place?coordinate=-23.5505,-46.6333")!, title: "Centro",
                        place: place),
                    title: "Centro", itemID: UUID(), model: nil)
            }
            card(width: 240, height: 160) {
                WeatherCard(
                    snapshot: AppLinkSnapshot(app: .weather, url: URL(string: "weather://")!, title: "São Paulo", place: place),
                    title: "São Paulo", itemID: UUID(), model: nil)
            }
            card(width: 240, height: 160) { WeatherBadgeOnGradient() }
            card(width: 120, height: 120) {
                AppLinkCard(
                    snapshot: AppLinkSnapshot(
                        app: .shortcuts, url: URL(string: "shortcuts://run-shortcut?name=Resumo")!, title: "Resumo do dia"),
                    title: "Resumo do dia")
            }
        }
        // Sem rede: o mapa fica com o pino de reserva e o Tempo, sem previsão.
        .environment(\.remoteContentAllowed, false)
    }

    private func card<Content: View>(width: CGFloat, height: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: width, height: height)
            .cardEmphasis(emphasis, kind: .appLink)
    }
}

#Preview("Selos: normais e esmaecidos", traits: .fixedLayout(width: 1420, height: 700)) {
    VStack(alignment: .leading, spacing: 24) {
        AppLinkBadgesRow(emphasis: 1)
        AppLinkBadgesRow(emphasis: 0.3)
    }
    .padding(24)
    .background(Theme.canvas)
}
#endif
