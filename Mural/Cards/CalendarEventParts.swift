import MuralKit
import SwiftUI

extension EventInfo {
    /// A cor do calendário nos filetes, pontos e blocos do cartão. Esmaecida quando o evento já passou, como o bloco de data
    /// que fica cinza.
    func accent(isPast: Bool) -> Color {
        Color(hex: calendarColorHex).opacity(isPast ? 0.5 : 1)
    }
}

/// O bloco de data dos cartões pequeno e médio: o mês ou o dia da semana em cima (vermelho do sistema, cinza se o evento passou)
/// e o dia em número grande.
struct CalendarEventDateBlock: View {
    let caption: String
    let day: String
    let isPast: Bool
    let dayFont: Font
    var alignment: HorizontalAlignment = .center

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(caption)
                .font(CardType.caption.weight(.semibold))
                .foregroundStyle(isPast ? Theme.cardMetadata : Color.primary)
            Text(day)
                .font(dayFont)
                .foregroundStyle(isPast ? Theme.cardMetadata : Color.primary)
        }
    }
}

/// A linha de cima dos cartões médio e grande: o cabeçalho do app e, à direita, o calendário do evento (ponto na cor dele e nome).
struct CalendarEventHeader: View {
    let event: EventInfo

    var body: some View {
        HStack(spacing: 6) {
            AppLinkHeader(app: .calendar)
            Spacer(minLength: 0)
            // O calendário vai na linha do cabeçalho: no corpo, o título perderia a segunda linha (o cartão tem 120 pt).
            if let name = event.calendarTitle, !name.isEmpty {
                HStack(spacing: 3) {
                    Circle().fill(Color(hex: event.calendarColorHex)).frame(width: 6, height: 6)
                    Text(name).font(CardType.caption).foregroundStyle(Theme.cardMetadata).lineLimit(1)
                }
                .accessibilityHidden(true)
            }
        }
    }
}

/// O evento como um bloco: a cor do calendário a 20 % com um filete forte à esquerda, o título e a hora dentro. Ocupa o quadro que
/// o pai der (a altura de um bloco da linha do tempo, ou a faixa inteira do dia inteiro) e mostra o que cabe nele, do mais para o
/// menos: título em duas linhas com a hora, título em uma linha com a hora, ou só o título. Com `continues`, o canto de baixo
/// fica reto: o evento segue além do que o bloco mostra.
struct CalendarEventBlock: View {
    let event: EventInfo
    let title: String
    let isPast: Bool
    var titleFont: Font = .subheadline.bold()
    var continues = false

    /// A forma do bloco: canto fixo e contínuo; embaixo reta quando o evento continua além do que o bloco mostra.
    static func shape(continues: Bool) -> UnevenRoundedRectangle {
        let bottom = continues ? 0 : Theme.eventBlockCorner
        return UnevenRoundedRectangle(
            topLeadingRadius: Theme.eventBlockCorner, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom,
            topTrailingRadius: Theme.eventBlockCorner, style: .continuous)
    }

    var body: some View {
        let accent = event.accent(isPast: isPast)
        let shape = Self.shape(continues: continues)
        let time = Text(CalendarEventFormat.timeText(event)).font(.caption).foregroundStyle(Theme.cardMetadata).lineLimit(1)
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(titleFont).lineLimit(2)
                time
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(titleFont).lineLimit(1)
                time
            }
            Text(title).font(titleFont).lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(accent.opacity(0.2), in: shape)
        // O papel por baixo do tom: as linhas de hora passam por trás do bloco, não por dentro dele.
        .background { ThemeFill(\.paper, in: shape) }
        .overlay(alignment: .leading) { Rectangle().fill(accent).frame(width: 3) }
        .clipShape(shape)
    }
}
