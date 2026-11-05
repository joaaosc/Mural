import AppKit
import MuralKit
import SwiftUI

/// Cartão de um app da Apple (Notas, Atalhos, Mapas, Calendário, Tempo): cabeçalho comum com o ícone e o nome do app, e o corpo
/// de cada um. O elemento de acessibilidade e o clique são do `CardButton`, por fora; o Liquid Glass fica só no cabeçalho.
struct AppLinkCard: View {
    let snapshot: AppLinkSnapshot
    let title: String
    var itemID = UUID()
    var model: BoardModel?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch snapshot.app {
        case .notes: notes
        case .shortcuts: shortcuts
        case .maps: MapPlaceCard(snapshot: snapshot, title: title, itemID: itemID, model: model)
        case .weather: WeatherCard(snapshot: snapshot, title: title, itemID: itemID, model: model)
        case .calendar:
            if let event = snapshot.event { CalendarEventCard(event: event, title: title) } else { generic }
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
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)
            Text(snapshot.subtitle ?? "Abrir no \(AppleAppCatalog.shared.displayName(for: appleApp))")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .paperSheet(tint: colorScheme == .dark ? nil : Color(nsColor: .systemYellow))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    /// O Atalhos: ladrilho em degradê da cor do app, símbolo e nome em branco.
    private var shortcuts: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [appleApp.tint, appleApp.tint.mix(with: .black, by: 0.4)], startPoint: .topLeading,
                        endPoint: .bottomTrailing))
            VStack(alignment: .leading, spacing: 6) {
                AppLinkHeader(app: appleApp, foreground: .white)
                Spacer(minLength: 0)
                Image(systemName: "square.2.layers.3d")
                    .font(.system(size: 20, weight: .semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
            }
            .foregroundStyle(.white)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .cardShadow()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    /// O Calendário sem evento (link colado de fora): nome e subtítulo.
    private var generic: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppLinkHeader(app: appleApp)
            Spacer(minLength: 0)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)
            if let subtitle = snapshot.subtitle {
                Text(subtitle).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .paperSheet()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

/// Ícone do app (16 pt) e nome localizado numa cápsula de vidro leve, tingida com a cor do app. O vidro é estático e só aqui.
struct AppLinkHeader: View {
    let app: AppleApp
    var foreground: Color = .primary

    var body: some View {
        HStack(spacing: 4) {
            Group {
                if let icon = AppleAppCatalog.shared.icon(for: app) {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: app.fallbackSymbol).resizable().scaledToFit().foregroundStyle(app.tint)
                }
            }
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
            Text(AppleAppCatalog.shared.displayName(for: app))
                .font(.caption2.weight(.medium))
                .foregroundStyle(foreground)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .glassEffect(.regular.tint(app.tint.opacity(0.18)), in: .capsule)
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
        .frame(width: 240, height: 120)
    }
    .padding(20)
}
#endif
